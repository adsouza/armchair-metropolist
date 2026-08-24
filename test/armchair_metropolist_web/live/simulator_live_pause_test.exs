defmodule ArmchairMetropolistWeb.SimulatorLivePauseTest do
  @moduledoc """
  Pausing, and — mostly — what pausing must refuse.

  The refusal tests carry the weight here. `commands_enabled?` reaches eleven of the
  seventeen `phx-click` sites in this view, and the six it misses include the two that
  matter most: a background cell and a placed block are plain `<div>` elements, and a
  `div` has no `disabled` attribute. So the obvious implementation — dim the buttons —
  leaves clicking the city itself fully working while the interface looks locked.
  Every test below that clicks the grid exists to redden if that happens.

  Each refusal is asserted against the engine's own city map as well as the rendered
  DOM. A view that merely failed to re-render would satisfy a DOM-only assertion while
  the command it was meant to refuse had already landed.
  """
  use ArmchairMetropolistWeb.SimulatorLiveCase

  defp city, do: CityEngine.default_city_id()

  defp pause(view), do: view |> element("#pause-toggle") |> render_click()

  defp city_map do
    {:ok, %{city_map: city_map}} = CityEngine.snapshot(city())
    city_map
  end

  describe "entering and leaving pause" do
    test "the toggle pauses the city, and the engine agrees", %{conn: conn} do
      {:ok, view, html} = live(conn, ~p"/")

      refute html =~ "pause-overlay"
      assert {:ok, %{paused?: false}} = CityEngine.snapshot(city())

      pause(view)

      # `render/1` rather than what `render_click/1` returned. The click handler assigns
      # nothing — `handle_info({:city_paused, _})` does — so the click's own diff still
      # carries the pre-pause markup and a second diff follows it immediately. Reading
      # the click's return value here asserts against the frame before the one this test
      # is about.
      assert render(view) =~ "Paused"
      assert has_element?(view, "#pause-overlay")
      assert {:ok, %{paused?: true}} = CityEngine.snapshot(city())
    end

    test "the toggle still works while paused, so the player is never trapped", %{conn: conn} do
      {:ok, view, _html} = live(conn, ~p"/")
      pause(view)
      assert has_element?(view, "#pause-overlay")

      # The catch-all that refuses every other event must not swallow this one. If it
      # does, the only way out of pause is the keyboard — and if the keyboard binding
      # regresses too, the city is unreachable until the tab is closed.
      pause(view)

      refute has_element?(view, "#pause-overlay")
      assert {:ok, %{paused?: false}} = CityEngine.snapshot(city())
    end

    test "the overlay carries its own resume button, reachable at any scroll position",
         %{conn: conn} do
      {:ok, view, _html} = live(conn, ~p"/")
      pause(view)

      # The header control scrolls out of view — measured at 76px of header against 174px
      # of scroll — so the overlay needs a resume affordance of its own rather than only
      # pointing at one the player may not be able to see.
      assert has_element?(view, "#pause-resume")

      view |> element("#pause-resume") |> render_click()

      refute has_element?(view, "#pause-overlay")
      assert {:ok, %{paused?: false}} = CityEngine.snapshot(city())
    end

    test "the spacebar reaches the same handler as the button", %{conn: conn} do
      {:ok, view, _html} = live(conn, ~p"/")

      # What the PauseControl hook pushes. Asserted separately from the button because
      # the two paths are only the same event by construction, not by necessity.
      render_hook(view, "toggle_pause", %{})

      assert has_element?(view, "#pause-overlay")
      assert {:ok, %{paused?: true}} = CityEngine.snapshot(city())
    end

    test "the button changes both glyph and pressed state", %{conn: conn} do
      {:ok, view, _html} = live(conn, ~p"/")

      assert has_element?(view, ~s{#pause-toggle[aria-pressed="false"] .hero-pause})

      pause(view)

      # Glyph as well as colour: a state carried by colour alone is invisible to a
      # player who cannot distinguish it.
      assert has_element?(view, ~s{#pause-toggle[aria-pressed="true"] .hero-play})
    end
  end

  describe "what pause refuses" do
    test "clicking an empty cell places nothing", %{conn: conn} do
      {:ok, view, _html} = live(conn, ~p"/")

      view
      |> element(~s{button[phx-click="select_type"][phx-value-type="residential"]})
      |> render_click()

      pause(view)

      view
      |> element(~s{[phx-click="place"][phx-value-x="0"][phx-value-y="0"]})
      |> render_click()

      refute CityMap.occupied?(city_map(), 0, 0)
      refute has_element?(view, ~s{#nodes [id="0:0"]})
    end

    test "clicking a placed block demolishes nothing", %{conn: conn} do
      {:ok, view, _html} = live(conn, ~p"/")
      place(view, "residential", 1, 1)
      assert CityMap.occupied?(city_map(), 1, 1)

      pause(view)

      view
      |> element(~s{[phx-click="demolish"][phx-value-x="1"][phx-value-y="1"]})
      |> render_click()

      assert CityMap.occupied?(city_map(), 1, 1)
      assert has_element?(view, ~s{#nodes [id="1:1"]})
    end

    test "a view-only event is refused too", %{conn: conn} do
      {:ok, view, _html} = live(conn, ~p"/")
      assert has_element?(view, "#toggle-legend-detail", "Hide detail")

      pause(view)

      view |> element("#toggle-legend-detail") |> render_click()

      # Nothing about collapsing the legend touches the simulation, which is the point:
      # the lockout is "the interface is inert", not "the city is protected". A guard
      # written per-command would have let this one through.
      assert has_element?(view, "#toggle-legend-detail", "Hide detail")
    end

    test "selecting a different type is refused", %{conn: conn} do
      {:ok, view, _html} = live(conn, ~p"/")

      view
      |> element(~s{button[phx-click="select_type"][phx-value-type="residential"]})
      |> render_click()

      pause(view)

      view
      |> element(~s{button[phx-click="select_type"][phx-value-type="park"]})
      |> render_click()

      # Refused, so the selection the player left behind is the one still armed.
      assert has_element?(view, ~s{button[phx-value-type="residential"][aria-pressed="true"]})
    end

    test "opening the reset dialog is refused", %{conn: conn} do
      {:ok, view, _html} = live(conn, ~p"/")
      place(view, "residential", 1, 1)

      pause(view)

      view |> element("#reset-city") |> render_click()

      refute has_element?(view, "#reset-confirmation")
    end
  end

  describe "a paused city and a fresh viewer" do
    test "mounting against a paused engine renders the paused state", %{conn: conn} do
      :ok = CityEngine.set_paused(city(), true)

      {:ok, view, html} = live(conn, ~p"/")

      # Seeded from snapshot/1 rather than assumed false, which is what makes a reload
      # and a second tab correct.
      assert html =~ "Paused"
      assert has_element?(view, "#pause-overlay")
    end

    test "pausing tells the client to silence the soundtrack, and resuming to restore it",
         %{conn: conn} do
      {:ok, view, _html} = live(conn, ~p"/")

      # This assertion is here because its absence went unnoticed: with every other test
      # in this file green, deleting the `push_event/3` from `handle_info({:city_paused,
      # _})` changed nothing that any of them could see. Silencing the music is part of
      # what the player asked for when they paused, so it needs an assertion of its own
      # rather than riding along with the overlay.
      pause(view)
      assert_push_event view, "game-paused", %{paused: true}

      pause(view)
      assert_push_event view, "game-paused", %{paused: false}
    end

    test "a pause broadcast reaches a view that did not initiate it", %{conn: conn} do
      {:ok, view, _html} = live(conn, ~p"/")

      broadcast({:city_paused, true})
      assert has_element?(view, "#pause-overlay")

      broadcast({:city_paused, false})
      refute has_element?(view, "#pause-overlay")
    end
  end
end
