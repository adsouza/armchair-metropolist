# Pausing the game

A player who needs to step away has, until now, had exactly one option on the web —
close the tab — and none at all on the desktop, where closing the window is not a
pause but a quit. This adds an explicit pause: a header button and the spacebar, both
of which halt the simulation clock and make the rest of the interface inert until the
player comes back.

Enabled on both build targets. The original request was desktop-only, but nothing in
the mechanism is desktop-specific and a divergence between the two products would be
a second thing to explain in the guide.

## What pause is, and where it lives

The clock is global. `TickServer` is a single process broadcasting `{:tick, n}` on one
`"city_tick"` topic to every engine at once, so stopping *it* would stop every
player's city on the server target. Pause therefore lives in `CityEngine`, which is
one process per `city_id`.

That is not a workaround; it is where the four existing freeze reasons already live.
`CityEngine` has four `handle_info({:tick, _}, …)` clauses that pattern-match a reason
to drop the pulse — no municipal bond yet, a bond not yet started, `metrics.stalled`,
and a pending union demand. Pause is a fifth member of that family.

### Pause is not persisted

The four existing freeze reasons are all *derived*: recomputed at hydration, never
stored, on the stated grounds that a stored flag would be a second copy of a fact the
city already determines and free to drift from it.

Pause is the opposite kind of thing — a player's intention rather than a property of
the city — and it is deliberately **not persisted either**, for a different reason:
the question "was the player paused when they quit?" stops being relevant the moment
they have gone. A relaunched or reloaded-after-linger city comes back running.

The consequence is bounded and worth stating plainly: a player who pauses and closes
the window loses the flag, never city state. Pause freezes the tick, so the map that
`terminate/2` writes is the map the `:DOWN` handler already wrote. **A paused city
takes the stalled city's shutdown path, not the running one** — including its
second-save-refused-`{:stale, _}` warning, already documented as harmless at
`save/2`. Within the engine's 30s linger a reload does come back paused, because the
engine is still alive and `snapshot/1` reports the flag; that is a side effect of
process lifetime, not a guarantee, and no test should pin it as one.

### Availability

Pause is available from mount onward, in every state — including the three where the
clock is already frozen (opening planning, a pending union demand, a stalled city).

The alternative, showing it only while the clock actually runs, was rejected: it makes
the control appear and disappear across three states, each needing its own conditional
and test, and it withdraws the interface lock precisely when a modal decision is on
screen and the player most wants to leave it untouched. With pause always available,
"Paused" means one thing the player can rely on — nothing changes and clicks are
ignored — and the tick clause is simply a no-op when the clock was already frozen.

## The lockout

This is the part that decides whether the feature works, and the naive version does
not.

`SimulatorLive` already has a `commands_enabled?` assign threaded to eleven buttons as
`disabled={not @commands_enabled?}`. Folding pause into it is tempting and wrong.
There are **seventeen** `phx-click` sites, and the six it does not cover include the
two that matter most: the background grid cells (`phx-click="place"`) and the placed
blocks (`phx-click="demolish"`) are plain `<div>` elements. A `div` has no `disabled`
attribute. Markup cannot gate the game's primary gesture, so a markup-only change
disables eleven buttons and leaves clicking the city itself working — a partial fix
that looks complete, which is worse than changing no markup at all.

`commands_enabled?` is therefore left alone, still meaning "connected?".

Enforcement is a catch-all clause in `handle_event/3`, placed above every existing
clause and below the pause toggle's own: while paused, every event other than the
toggle is refused. Two properties earn it its place:

* it covers `div` and `button` alike, because it acts on the event rather than the
  element; and
* it **fails safe** — an event handler added a year from now is refused while paused
  without anyone remembering to add it to a list.

The new clauses must sit immediately adjacent to the existing `handle_event` block.
This repo compiles `lib` and `test/support` with `--warnings-as-errors`, and Elixir's
ungrouped-clauses warning is a build failure here, not advice.

### What this deliberately does not do

The engine does not refuse commands. It only stops the clock. That follows an explicit
existing decision, recorded at the stalled-city tick clause: *"Not a lockout:
`handle_call({:place, …})` does not tick, so a player with money left can still
build."* In this codebase, freezing the clock and refusing commands are separate
concerns, and pause does not merge them.

The cost is that a crafted websocket frame could still issue a command while paused,
and that a second tab which has not yet processed the pause broadcast could land one
click. Neither is a threat: the city is the player's own, the game is single-player,
and the worst outcome is one building placed. Buying immunity would cost an allowlist
in the engine that every future command must remember to join, plus error handling at
every call site, plus a contradiction of the rule above.

## Wiring

`CityEngine` gains `paused?` in its state, a `set_paused/2` call that flips it and
broadcasts `{:city_paused, paused?}` on the city's own topic, the fifth tick clause,
and a `paused?` key in what `snapshot/1` returns. Extending that return map is safe:
every reader in `lib` and `test` destructures it partially, so no existing assertion
sees the new key.

The paused tick clause goes **first** among the five, so a paused city is dropped
before any other condition is examined and the reason a reader finds first is the one
the player was told.

The names, so that nothing has to be invented downstream: the client event is
`"toggle_pause"`, the engine broadcast is `{:city_paused, paused?}`, and the pushed
audio event is `"game-paused"` carrying `%{paused: boolean}`.

`SimulatorLive` holds a `paused?` assign, seeded from `snapshot/1` at mount so a
reload or a second tab renders the true state rather than assuming running. The assign
is updated only by `handle_info({:city_paused, …})`, never optimistically at the
click — so the acting tab and every other tab travel the same path and cannot
disagree with the engine.

## What the player sees

**The overlay** covers the viewport at `z-[60]`, above all three existing layers (the
union-demand dialog at `z-40`; the reset confirmation and the volume panel at `z-50`).
Pausing over an open dialog therefore covers it and unpausing reveals it untouched —
no state is mutated and the player returns exactly where they were.

It is tinted more lightly than the existing modals — around `bg-base-content/25`
against their `/40` and `/45` — and carries **no** `backdrop-blur`: the requirement is that the city stay readable behind it. It does
capture pointer events, so hover states and tooltips die too and the interface reads
as inert rather than merely dimmed. A centred card names the state and gives the
resume hint.

The card is a `role="status"` live region, **not** a `role="dialog"` with
`aria-modal`. Because pause is available during a pending union demand, a dialog here
would put two `aria-modal` elements on screen simultaneously, which genuinely confuses
assistive technology. Status semantics announce the change and leave one real control.

**The button** sits beside the audio controls and Reset in the header's actions slot,
reusing their measured `min-h-6` 24px-target sizing. It shows `hero-pause` and
`aria-pressed="false"` while running, and `hero-play` with an accent treatment and
`aria-pressed="true"` while paused, so the changed state is carried by both the glyph
and the colour rather than colour alone.

It has to stay clickable *through* the overlay, which needs a z-index above it.
Whether that works depends on whether anything in the app layout's header creates a
stacking context, so it is to be **verified in a browser, not asserted**. If it does
fight, the fallback is a resume button inside the overlay card; the spacebar path is
unaffected either way.

## Spacebar

Space normally activates whatever button has focus, and this game is entirely
click-driven, so after any click a naive handler would both pause and re-fire the last
button the player touched. Space is therefore intercepted and always means pause.
Enter still activates buttons, so keyboard operation is intact; a side benefit is that
space can no longer accidentally fire a focused "Wipe city" or "Accept demand".

A small `PauseControl` hook does this, following `desktop_zoom.js`'s shape exactly:
the handler is stored on the hook, added in `mounted()`, removed in `destroyed()`. It
listens on `window` in the **capture** phase, matching `game_audio.js`'s Escape
handler, so nothing can `stopPropagation()` the event first. It ignores `event.repeat`
so holding space does not oscillate, calls `preventDefault()`, and pushes the toggle.

Two decisions worth recording because both are easy to get wrong:

* `phx-window-keydown` with `phx-key=" "` would deliver the event but **cannot
  `preventDefault()`**. It would pause *and* re-fire the focused button. That is why
  this is a hook and not a binding.
* The hook takes **no `phx-update="ignore"`**. That attribute is mandatory for hooks
  which manage their own DOM, and this one manages none; applying it here would freeze
  the button's markup and silently defeat the changed appearance the design calls for.

## Audio

Pausing stops the ambient soundtrack and unpausing restarts it, via a pushed event
that `GameAudio` handles with its existing `stopMusic()` and `startMusic()` methods.
`startMusic()` already no-ops unless audio is enabled and the context is running, so
resuming honours the player's saved on/off and volume settings, and pause never
touches the persisted preference.

## The guide

`docs/PLAYING.md` needs a manual edit, and it is a **falsification rather than an
addition**. Its "The controls" section opens "There are four everyday controls, and
the middle two are the same gesture on the same square" — both the count and "the
middle two" become wrong once pause joins the list. That section is hand-written
prose, not one of the generated blocks, so `playing_guide_test.exs` will not fail
while the sentence quietly lies. The neighbouring sentence must be rewritten, not
appended to.

## Testing

Written to fail against the specific defects this design can produce, not to cover
lines.

**The clock.** A paused city dropping a tick has to be shown against a running
control, in the same test: a fixture where the only city is paused cannot distinguish
"the clause fired" from "no tick arrived", because both leave `city_map.tick`
unchanged. Also: `snapshot/1` reports the flag, the broadcast arrives, and resuming
actually resumes.

**The lockout.** `place` and `demolish` refused while paused are the two assertions
that matter, because they are the two the markup cannot gate — dropping the catch-all
clause must redden them. Every other `phx-click` event is covered too, and the toggle
itself must still work while paused, or the player is trapped.

**Mount.** A view mounting against an already-paused engine renders the paused state.
What this pins is the mechanism — that mount reads `paused?` from `snapshot/1` rather
than assuming running — which is what makes a second tab correct. The engine in that
test is paused by the test itself, not by surviving a linger.

**Not tested:** that pause survives a relaunch, or a reload after the linger. It does
not, by design. A test built on the reload-within-linger case would be pinning process
lifetime as a guarantee, which this design explicitly refuses to promise.
