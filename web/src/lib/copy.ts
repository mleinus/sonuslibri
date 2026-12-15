/// Puts text on the clipboard, from a click. Browsers keep the clipboard API from pages served
/// over plain http, as this server's page is on a home network; there the field showing the
/// text is selected and copied the older way, which browsers still allow on a click.
export async function copyText(text: string, field: HTMLInputElement | undefined): Promise<boolean> {
  if (globalThis.isSecureContext && navigator.clipboard) {
    try {
      await navigator.clipboard.writeText(text)
      return true
    } catch {
      // Refused, as without the permission: the older way below.
    }
  }
  if (!field) return false
  field.focus()
  field.select()
  try {
    return document.execCommand('copy')
  } catch {
    return false
  }
}
