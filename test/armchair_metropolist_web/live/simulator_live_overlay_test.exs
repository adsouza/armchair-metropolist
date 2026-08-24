defmodule ArmchairMetropolistWeb.SimulatorLiveOverlayTest do
  @moduledoc """
  One invariant, for every full-screen overlay this view renders: none of them may be a
  descendant of `<main>`.

  `Layouts.app` wraps its inner block in `<div class="mx-auto w-fit max-w-full space-y-4">`,
  and Tailwind v4 compiles `space-y-4` to
  `:where(& > :not(:last-child)) { margin-block-end: 1rem }` — a *bottom* margin on every
  child but the last, inverted from v3's top-margin-on-all-but-first. On a box with both
  `top: 0` and `bottom: 0`, a bottom margin reduces the computed height. Measured in a
  browser at 1280x720, `#reset-confirmation` rendered 704px tall against a 720px viewport
  and left a 16px strip along the bottom edge through which `document.elementFromPoint`
  reached a live grid cell — so a player could place a block through a modal asking whether
  to discard the city.

  ## Why this asserts position rather than pixels

  ExUnit renders markup; it does not compute styles, so the 16px cannot be measured here.
  What can be pinned is the structural cause: an overlay that is not inside `<main>` is not
  inside that wrapper and cannot inherit its spacing. That is also the fix that survives —
  a `m-0` utility would work today only because Tailwind's `:where()` gives the space-y rule
  specificity 0.

  ## Why it sweeps rather than naming the three

  `overlays_inside_main/1` finds *every* `fixed inset-0` element under `<main>`, so a
  fourth overlay added inside the layout next year fails this test without anyone
  remembering it exists. Naming the three known ids would have tested only the bugs already
  fixed.
  """
  use ArmchairMetropolistWeb.SimulatorLiveCase

  # Every full-screen overlay carries both, and neither appears on anything else in this
  # view. Matching on the class pair rather than on ids is what makes this catch overlays
  # that do not exist yet.
  defp overlays_inside_main(html) do
    html
    |> LazyHTML.from_document()
    |> LazyHTML.query(~s{main [class*="fixed"][class*="inset-0"]})
    |> LazyHTML.attribute("id")
  end

  defp main_present?(html) do
    html |> LazyHTML.from_document() |> LazyHTML.query("main") |> Enum.any?()
  end

  describe "full-screen overlays escape the layout's spacing wrapper" do
    test "the reset confirmation", %{conn: conn} do
      {:ok, view, _html} = live(conn, ~p"/")
      place(view, "residential", 1, 1)

      view |> element("#reset-city") |> render_click()
      html = render(view)

      # Both guards are here so a passing assertion below cannot be vacuous: one proves the
      # overlay actually rendered, the other proves `main` exists for it to be inside of.
      assert has_element?(view, "#reset-confirmation")
      assert main_present?(html)

      assert overlays_inside_main(html) == []
    end

    @tag treasury: 1_000.01
    test "the union demand dialog", %{conn: conn} do
      {:ok, view, html} = live(conn, ~p"/")

      assert has_element?(view, "#union-demand-dialog")
      assert main_present?(html)

      assert overlays_inside_main(html) == []
    end

    test "the pause overlay", %{conn: conn} do
      {:ok, view, _html} = live(conn, ~p"/")

      view |> element("#pause-toggle") |> render_click()
      html = render(view)

      assert has_element?(view, "#pause-overlay")
      assert main_present?(html)

      assert overlays_inside_main(html) == []
    end
  end
end
