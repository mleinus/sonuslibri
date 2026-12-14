import type { Book, Chapter } from './types'

export interface OutlineRow {
  chapter: Chapter
  /// Where it begins in the book, in seconds, and how long it is.
  start: number
  seconds: number
  /// Set on the first chapter of each disc of a set.
  disc?: number
}

const length = (chapter: Chapter) => chapter.files.reduce((sum, file) => sum + file.duration, 0)

/// The book's chapters with where each begins; a chapter that opens a disc says which.
export function outline(book: Book): OutlineRow[] {
  let start = 0
  let disc: number | undefined
  return book.chapters.map((chapter) => {
    const row: OutlineRow = { chapter, start, seconds: length(chapter) }
    const own = chapter.files[0]?.disc
    if (own !== undefined && own !== disc) row.disc = disc = own
    start += row.seconds
    return row
  })
}

export interface Place {
  /// The file (or piece of one) sounding, its chapter, and how far into the piece.
  file: string
  chapter: string
  offset: number
  /// Where the piece begins and ends in the book.
  start: number
  ends: number
  /// Where the moment is in the file on disk: a chapter cut from a longer file (its own
  /// chapter marks) is a stretch of it, beginning at its clip start.
  inFile: number
  /// The file on disk, the same for every piece cut from it.
  source: string
}

/// The file sounding at a moment of the book, and how far into it that is.
export function locate(book: Book, at: number): Place | null {
  let start = 0
  for (const chapter of book.chapters) {
    for (const file of chapter.files) {
      if (at < start + file.duration) {
        const offset = Math.max(0, at - start)
        return { file: file.id, chapter: chapter.id, offset, start, ends: start + file.duration, inFile: (file.clipStart ?? 0) + offset, source: file.storedName ?? file.id }
      }
      start += file.duration
    }
  }
  return null
}

/// Where a chapter or a file begins in the book.
export function startOf(book: Book, id: string): number {
  let start = 0
  for (const chapter of book.chapters) {
    if (chapter.id === id) return start
    for (const file of chapter.files) {
      if (file.id === id) return start
      start += file.duration
    }
  }
  return start
}

/// Moving the picked chapters one step up or down: the place they go before, counted in the
/// list as it stands (what the server's move takes). Null when they are at that end already.
export function nudge(order: string[], picked: Set<string>, by: -1 | 1): number | null {
  const places = order.flatMap((id, index) => (picked.has(id) ? [index] : []))
  if (!places.length) return null
  const to = by < 0 ? places[0]! - 1 : places.at(-1)! + 2
  return to < 0 || to > order.length ? null : to
}
