import { clock, longDuration } from './format'

/// A book found in a catalogue (the part of the server's BookResult the page shows).
export interface BookResult {
  id: string
  source: string
  title: string
  author: string
  narrator?: string
  year?: number
  genres: string[]
  description: string
  recordings: { id: string; narrators: string[]; minutes?: number; year?: number; publisher: string; chapterCount: number }[]
  series?: string
  seriesNumber?: string
  language?: string
  edition?: string
  isbn?: string
  /// Where the catalogue keeps its pictures: only whether there are any matters here, as the
  /// server fetches them (`/found/picture`).
  thumbnailURL?: string
  coverURL?: string
}

/// What a search answers.
export interface Search {
  results: BookResult[]
  problems: string[]
  /// For a result found in more than one catalogue: it and the same book in the others that
  /// have something the book lacks, ticked together when it is clicked.
  same: Record<string, string[]>
  /// The same book in the other catalogues, with nothing the book lacks in what the search
  /// found: left unticked unless their full details fill a gap (`/found/fills`).
  more?: Record<string, string[]>
  /// The line under each result's title: author, edition, reader, series, year, language.
  lines: Record<string, string>
  /// The catalogues switched on that have chapter lists.
  chapterSources: string[]
}

/// A chapter as a list has it: where it starts in the book and how long it is, in seconds.
export interface Mark {
  title: string
  start: number
  duration: number
}

/// "Lasse Kuusela · 11 h 30 min · 2004 · 24 chapters": a recording as its menu names it.
export function recordingLabel(recording: BookResult['recordings'][number]): string {
  const parts = [recording.narrators.length ? recording.narrators.join(', ') : 'Unknown narrator']
  if (recording.minutes) parts.push(playTime(recording.minutes))
  if (recording.year) parts.push(String(recording.year))
  if (recording.chapterCount > 0) parts.push(`${recording.chapterCount} chapters`)
  return parts.join(' · ')
}

/// "11 h 30 min", "45 min".
export function playTime(minutes: number): string {
  const h = Math.floor(minutes / 60), m = minutes % 60
  return h === 0 ? `${m} min` : m === 0 ? `${h} h` : `${h} h ${m} min`
}

/// "Finna, Kirjasampo, and AudioSilo": each catalogue's name once.
export const sourceNames = (names: string[]): string => new Intl.ListFormat('en', { type: 'conjunction' }).format([...new Set(names)])

/// A result chosen to take details from, with what it has to give.
export interface Picked {
  result: BookResult
  recording?: string
  narrator?: string
  chapters: Mark[]
  chapterCount: number
  /// What its chapter list would do to the book's chapters.
  chapterUse: 'rename' | 'split' | 'keep'
  /// The details it has (the server's field names).
  offers: string[]
  /// What it has for each of them, as the book would show it.
  values?: Record<string, string>
  /// The chapters of the book and of the list that don't line up with the other's.
  offTimes?: { ours: number[]; theirs: number[] }
}

export interface Found {
  picked: Picked[]
  /// Where each detail is taken from unless chosen otherwise: a result's id or "all". A
  /// detail the book keeps has none.
  take: Record<string, string>
  /// The details the book lacks.
  missing: string[]
  /// The book's own chapters, on its timeline.
  ours: Mark[]
  /// The book's length in seconds.
  duration: number
}

/// One line of the book's chapters beside a list's, as the server compares them.
export interface Comparison {
  source: string
  recording: string
  summary: string
  lines: {
    ours: { index: number; title: string; start: number } | null
    theirs: { index: number; title: string; start: number } | null
    /// How much later the list's chapter starts, when both have it.
    offset: number | null
    sameName: boolean
    /// Where a chapter only the list has would begin in the book, when compared by time.
    at: number | null
  }[]
}

export const keep = 'keep'
export const all = 'all'

/// Two starts this close, in seconds, are the same chapter break (the server's ChapterComparison.tolerance).
export const tolerance = 15

/// Where a detail is taken from: the choice made in the dialog while it still applies (a
/// result that has it, or genres from all of them), else the server's suggestion. null keeps it.
export function resolved(field: string, found: Found, choice: Record<string, string>): string | null {
  const offered = found.picked.filter((one) => one.offers.includes(field))
  const chosen = choice[field]
  if (chosen === keep) return null
  if (chosen === all) return offered.length > 1 ? all : (offered[0]?.result.id ?? null)
  if (chosen && offered.some((one) => one.result.id === chosen)) return chosen
  return found.take[field] ?? null
}

/// A value shortened to one line for a menu: "Kirjasampo: Seitsemän veljestä".
export function short(text: string, most = 60): string {
  const line = text.replace(/\s+/g, ' ').trim()
  return line.length > most ? `${line.slice(0, most)}…` : line
}

/// The length of a list: where its last chapter ends.
export const lengthOf = (marks: Mark[]): number => {
  const last = marks.at(-1)
  return last ? last.start + last.duration : 0
}

/// "same", "+3 s", "−1:12": how far apart two starts are.
export function apart(seconds: number): string {
  if (Math.abs(seconds) < 0.5) return 'same'
  const sign = seconds > 0 ? '+' : '−'
  return Math.abs(seconds) < 60 ? `${sign}${Math.round(Math.abs(seconds))} s` : sign + clock(Math.abs(seconds))
}

/// What using a list's times and names does to the book, as Fetch Metadata on the Mac says it.
export function chapterNote(list: Mark[], bookChapters: number, bookSeconds: number, times: boolean, names: boolean): string {
  if (!times && !names) return 'Your chapters stay as they are.'
  if (!times) {
    return list.length === bookChapters
      ? `Your ${bookChapters} chapters keep their times and get these names, in order.`
      : `You have ${bookChapters} chapters and the list has ${list.length}; names are used in order as far as they go.`
  }
  if (bookSeconds <= 0) return 'Add the files first: the book is split into chapters at the listed times.'
  const recording = lengthOf(list)
  const lengths = `This recording is ${longDuration(recording)}; your files are ${longDuration(bookSeconds)}.`
  const naming = names ? '' : list.length === bookChapters ? ' Your chapter names stay, in order.' : ' The chapters are numbered.'
  if (Math.abs(bookSeconds - recording) <= Math.max(30, recording * 0.01)) {
    return `${list.length} chapters. The book is split at their times, cutting files where a chapter starts inside one.${naming} ${lengths}`
  }
  return `${lengths} The lengths differ, so chapter breaks may land in the wrong places; pick another recording or use names only.`
}

/// The details in the order the book panel has them.
export const fieldOrder = ['Title', 'Author', 'Narrator', 'Series', 'Genres', 'Year', 'Language', 'Description', 'Cover', 'Chapters']

/// Each name once, whatever its case: a list keyed by name can't hold one twice.
export function once(names: string[]): string[] {
  const seen = new Set<string>()
  return names.filter((name) => {
    const key = name.toLowerCase()
    return !seen.has(key) && !!seen.add(key)
  })
}

/// Why the same book in these catalogues wasn't ticked with the one clicked, as the Mac says it.
export function leftOutNote(sources: string[]): string {
  const names = sourceNames(sources)
  return sources.length === 1
    ? `${names} has this book too, with nothing yours is missing; tick it to use it anyway.`
    : `${names} have this book too, with nothing yours is missing; tick one to use it anyway.`
}
