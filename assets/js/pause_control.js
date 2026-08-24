// Space is *intercepted*, not merely observed.
//
// It is the browser's own activation key for a focused button, and this game is
// entirely click-driven — legend types, Begin sim, bond issues, union responses — so
// after any click there is a focused button sitting there waiting to be re-fired. A
// listener that only added behaviour would pause and repeat the player's last action
// in the same keystroke.
//
// Nothing is lost by taking the key: Enter also activates buttons, so keyboard
// operation is intact. A side benefit is that space can no longer accidentally fire a
// focused "Wipe city" or "Accept demand".
export const PauseControl = {
  mounted() {
    this.handleKeydown = event => {
      if (event.key !== " ") return

      // Key repeat fires many times a second while the key is held, which would
      // oscillate pause rather than toggle it.
      if (event.repeat) return

      // The capture phase, and `preventDefault`, are both load-bearing. Capture runs
      // before anything else can `stopPropagation` the event away from us, and
      // `preventDefault` is what suppresses the focused button's activation.
      //
      // This is also why the binding is a hook and not `phx-window-keydown` with
      // `phx-key=" "`: that would deliver the key perfectly well, but it cannot
      // prevent the default action, so space would pause *and* click.
      event.preventDefault()
      this.pushEvent("toggle_pause", {})
    }

    window.addEventListener("keydown", this.handleKeydown, true)
  },

  destroyed() {
    window.removeEventListener("keydown", this.handleKeydown, true)
  },
}
