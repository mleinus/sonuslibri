/// A `<details>` menu (a pull-down button) closes when the pointer goes down anywhere else, and
/// on Escape, which hands the focus back to its button.
export function closesAway(details: HTMLDetailsElement) {
  const away = (event: PointerEvent) => {
    if (details.open && !details.contains(event.target as Node)) details.open = false
  }
  const escape = (event: KeyboardEvent) => {
    if (event.key !== 'Escape' || !details.open) return
    event.preventDefault()
    details.open = false
    details.querySelector('summary')?.focus()
  }
  document.addEventListener('pointerdown', away)
  details.addEventListener('keydown', escape)
  return () => {
    document.removeEventListener('pointerdown', away)
    details.removeEventListener('keydown', escape)
  }
}
