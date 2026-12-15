/// One setting as the server describes it, the program's own or a plugin's.
export interface Setting {
  key: string
  kind: string
  label: string
  help: string
  value: unknown
  choices?: { value: string | number; label: string }[]
  /// It can't be changed now, and `why`.
  locked?: boolean
  why?: string
  min?: number
  max?: number
  step?: number
  unit?: string
  prompt?: string
}

/// Someone the server turned away lately, as Settings › Access lists them.
export interface TurnedAway {
  address: string
  /// When last, as the server writes a time.
  last: string
  /// Visits: what a page or a program asks at once counts once.
  times: number
}

/// When someone was last turned away, and how often: "Today 18:42, 3 times".
export function seenAt(away: TurnedAway, now = new Date()): string {
  const last = new Date(away.last)
  const day = (date: Date) => new Date(date.getFullYear(), date.getMonth(), date.getDate()).getTime()
  const days = Math.round((day(now) - day(last)) / 86_400_000)
  const time = last.toLocaleTimeString(undefined, { hour: '2-digit', minute: '2-digit' })
  const when = days === 0 ? `Today ${time}` : days === 1 ? `Yesterday ${time}` : `${last.toLocaleDateString(undefined, { day: 'numeric', month: 'short' })} ${time}`
  return away.times > 1 ? `${when}, ${away.times} times` : when
}

export interface Section {
  id: string
  title: string
  groups: { title: string; note: string; settings: Setting[] }[]
}

export interface Plugin {
  id: string
  name: string
  summary: string
  about: string
  version: string
  author: string
  section: string
  on: boolean
  settings: Setting[]
  /// A home server: what is still needed before books can be sent to it.
  missing?: string | null
  /// A service books are sent to: whether it is added in Services. Other features have none.
  added?: boolean
}

/// `GET /api/settings`.
export interface SettingsView {
  sections: Section[]
  plugins: Plugin[]
  /// Which catalogues Fetch Metadata searches: its menu, not a row of Settings.
  searchCatalogues: Setting
  /// The catalogues with chapter lists: those Fetch Chapters offers.
  chapterCatalogues?: string[]
  access: { name: 'local' | 'password' | 'open' | 'undecided'; locked: string | null }
}

/// A library folder on a home server, as its check lists them.
export interface ShelfFolder {
  libraryID: string
  libraryName: string
  folderID: string
  path: string
}

/// A disc database a plugin asks.
export interface DiscService {
  id: string
  kind: 'MusicBrainz' | 'CDDB'
  name: string
  address: string
  greeting: string
  enabled: boolean
}

export type Control = 'switch' | 'select' | 'checks' | 'colour' | 'text' | 'pattern' | 'tags' | 'number' | 'secret' | 'library' | 'offsets' | 'services' | 'fixed'

const controls: Record<string, Control> = {
  toggle: 'switch', choice: 'select', set: 'checks', colour: 'colour', path: 'text', list: 'tags',
  number: 'number', text: 'text', pattern: 'pattern', secret: 'secret', library: 'library', offsets: 'offsets', services: 'services',
}

/// What a setting is drawn with. One set elsewhere, or of a kind newer than this page,
/// is shown as a line that can't be changed.
export function control(setting: Setting): Control {
  return controls[setting.kind] ?? 'fixed'
}

export function writable(setting: Setting): boolean {
  return !setting.locked && control(setting) !== 'fixed'
}

/// The sections in the server's order, each with the plugins that belong under it.
export function sectionsWithPlugins(sections: Section[], plugins: Plugin[]): (Section & { plugins: Plugin[] })[] {
  return sections.map((section) => ({ ...section, plugins: plugins.filter((plugin) => plugin.section === section.id) }))
}

/// A section's features as its page shows them: of the services (places books are sent), the
/// ones added and the ones that can still be added; then the features that aren't services.
export function features(plugins: Plugin[]): { added: Plugin[]; addable: Plugin[]; others: Plugin[]; services: number } {
  return {
    added: plugins.filter((plugin) => plugin.added === true),
    addable: plugins.filter((plugin) => plugin.added === false),
    others: plugins.filter((plugin) => plugin.added === undefined),
    services: plugins.filter((plugin) => plugin.added !== undefined).length,
  }
}
