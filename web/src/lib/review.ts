/// The `finding` part of the state: listening for chapters and books waiting for a look.
export interface FindingView {
  canListen: boolean
  whyNot?: string
  /// Books whose found chapters wait to be looked at.
  review: string[]
  hearing: { book: string; fraction?: number; now: boolean }[]
  file?: string
  /// Where it is heard, when a Mac has a part in it: "Listening on your Mac".
  place?: string
  /// The chapters heard so far in the book being listened to now.
  found: { title: string; start: number; heard: string }[]
  lookingUp: string[]
}

/// A chapter beginning heard in the audio.
export interface Heading {
  id: string
  title: string
  start: number
  /// The words heard there.
  heard: string
  skipped: boolean
  /// The name given to it here, when one was.
  name?: string
}

export interface CatalogueMatch {
  id: string
  source: string
  title: string
  author: string
  narrator?: string
  year?: number
  thumbnailURL?: string
}

export interface ReviewView {
  title: string
  author: string
  match: CatalogueMatch | null
  opening: { title?: string; authors: string[]; narrators: string[]; edition?: string } | null
  list: { source: string; recording: string; count: number; length: string; sameLength: boolean } | null
  analysed: boolean
  found: number
  heardNote: string
  concerns: string[]
  /// What can be done with what was found, the best first.
  options: { id: string; title: string }[]
  lookingUp: boolean
  hearing: boolean
}

export interface ComparedChapter {
  index: number
  title: string
  start: number
}

export interface CompareView {
  source: string
  recording: string
  lines: { ours: ComparedChapter | null; theirs: ComparedChapter | null; offset: number | null; sameName: boolean }[]
}

/// The headings left out once one is left out or taken back in. The server replaces its set.
export const skippedAfter = (headings: Heading[], id: string, skip: boolean): string[] =>
  headings.filter((heading) => (heading.id === id ? skip : heading.skipped)).map((heading) => heading.id)

/// Every name given once one is changed; an emptied name goes back to what was heard.
export function namesAfter(headings: Heading[], id: string, name: string): Record<string, string> {
  const names: Record<string, string> = {}
  for (const heading of headings) {
    const given = heading.id === id ? name.trim() : heading.name
    if (given) names[heading.id] = given
  }
  return names
}

/// "Listening for chapters · 40%" for a book being listened to, or nothing.
export function hearingOf(finding: FindingView | null | undefined, book: string): string | null {
  const one = finding?.hearing.find((each) => each.book === book)
  if (!one) return null
  if (!one.now) return 'Waiting to be listened to'
  return `${finding?.place ?? 'Listening for chapters'}${one.fraction === undefined ? '' : ` · ${Math.round(one.fraction * 100)}%`}`
}
