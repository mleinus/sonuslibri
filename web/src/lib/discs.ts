import type { OutlineRow } from './outline'
import type { Activity, Book, Chapter, DiscCheck, TrackCheck } from './types'

export interface DiscTrack {
  number: number
  name: string
  include: boolean
}

/// The disc in the drive, and how it is going to be imported.
export interface DiscSession {
  /// The disc's shown name.
  disc: string
  tracks: DiscTrack[]
  /// The disc databases are being asked.
  working: boolean
  trying?: string
  matches: { id: string; service: string; album: string; artist: string; year?: string; discNumber?: number; discCount?: number }[]
  chosen?: string
  target: string
  title: string
  author: string
  narrator: string
  number: number
  /// The discs the book it goes into has already, and those being read for it now.
  done?: number[]
  ripping?: number[]
  discCount: string
  discLabel: string
  editions: { id: string; source: string; title: string; author: string; narrator?: string; year?: string }[]
  edition?: string
  findingEditions: boolean
  editionNote?: string
  hasCover: boolean
  lossless: boolean
  asSingleFile: boolean
  music: boolean
  unattended: boolean
  importing: boolean
  canImport: boolean
  error?: string
  askAgain: boolean
  askAgainText: string
}

/// The `discs` part of the state.
export interface DiscsView {
  drives: { name: string; offset?: number; note: string }[]
  session: DiscSession | null
  /// A set of discs being imported one after another: its book and the discs still to come.
  set: { book: string; remaining: number[]; count?: number; done: number[]; ripping: number[] } | null
  /// Discs imported half way.
  waiting: { key: string; label: string; progress: string; book: string }[]
  lines: string[] | null
}

export type DiscStage = 'noDrive' | 'empty' | 'found' | 'importing'

/// What the Import CD view is about now.
export function discStage(discs: DiscsView, rips: Activity[], hasDrive = false): DiscStage {
  if (rips.length || discs.session?.importing) return 'importing'
  if (discs.session) return 'found'
  // The state names only drives with something to say; `hasDrive` is what the server has.
  return discs.drives.length || hasDrive ? 'empty' : 'noDrive'
}

/// "Myrskylyhty, disc 2 of 11": the book and the disc's place in its set, as far as known.
export function headline(session: DiscSession): string {
  if (!session.title) return session.disc
  const count = Number(session.discCount)
  if (count === 1) return session.title
  return `${session.title}, disc ${session.number}${count > 1 ? ` of ${count}` : ''}`
}

/// The row for the disc in the drive before its import starts.
export function sessionDots(session: DiscSession): DiscDot[] {
  return discDots(Number(session.discCount) || null, session.done ?? [], [...(session.ripping ?? []), session.number])
}

/// The most discs a set may have, as the server holds a count to.
const largestSet = 999

export interface DiscDot {
  number: number
  state: 'done' | 'now' | 'todo'
}

/// The row of discs of a set: one for each, saying whether it is in the book, being read
/// now, or still to come. A set whose size isn't known shows only the discs known of.
export function discDots(count: number | null | undefined, done: number[], now: number[]): DiscDot[] {
  // What comes from outside is held to what a set can be, whatever it says.
  const real = (number: number) => Number.isInteger(number) && number >= 1 && number <= largestSet
  if (count != null && !real(count)) count = count > largestSet && Number.isFinite(count) ? largestSet : null
  done = done.filter(real)
  now = now.filter(real)
  const last = Math.max(count ?? 0, ...done, ...now)
  const dots: DiscDot[] = []
  for (let number = 1; number <= last; number++) {
    const state = now.includes(number) ? 'now' : done.includes(number) ? 'done' : 'todo'
    if (count || state !== 'todo') dots.push({ number, state })
  }
  return dots
}

/// Beside a disc's light: how many of its tracks are in doubt ("2 may have errors"), or the
/// first thing found for a disc checked before its tracks were kept.
export function doubtNote(check: DiscCheck | undefined): string {
  if (!check || check.level === 'good') return ''
  if (check.tracks?.length) return `${check.tracks.length} may have errors`
  return check.notes[0] ?? ''
}

/// What a track in doubt is said to have: "Doesn't match AccurateRip or CUETools".
export function doubtText(track: TrackCheck): string {
  const differing = track.services.filter((one) => one.verdict === 'differs').map((one) => one.service)
  const text = [...(differing.length ? [`doesn't match ${differing.join(' or ')}`] : []), ...track.found].join('; ')
  return text.charAt(0).toUpperCase() + text.slice(1)
}

/// The tracks in doubt a chapter holds, by the disc and track of its files.
export function doubtsOf(book: Book, chapter: Chapter): TrackCheck[] {
  const found = chapter.files.flatMap((file) =>
    file.disc === undefined || file.track === undefined ? [] : (book.discChecks?.[file.disc]?.tracks ?? []).filter((one) => one.track === file.track),
  )
  return [...new Set(found)]
}

/// Where a disc's track begins in the book, how long it is, and the chapter it is in;
/// undefined when no file is that track (a disc kept as one file).
export function trackStart(rows: OutlineRow[], disc: number, track: number): { row: OutlineRow; at: number; seconds: number } | undefined {
  for (const row of rows) {
    let at = row.start
    for (const file of row.chapter.files) {
      if (file.disc === disc && file.track === track) return { row, at, seconds: file.duration }
      at += file.duration
    }
  }
  return undefined
}
