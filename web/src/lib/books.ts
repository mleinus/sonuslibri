import type { BookAction, BookSummary } from './types'

/// The sidebar's lists, each by what a book must be to be in it. The Mac app's lists.
/// What is asked before books are removed: a click on the wrong book must not cost it.
export function removalQuestion(books: BookSummary[], audiobooks: number): { title: string; message: string; button: string } {
  const one = books.length === 1
  const what = one ? `“${books[0]!.title || 'Untitled'}”` : `${books.length} books`
  const goes = one ? 'Its audio in the library is deleted.' : 'Their audio in the library is deleted.'
  const stays = audiobooks === 0 ? '' : audiobooks === 1 && one ? ' The audiobook made of it stays where it is.' : ' The audiobooks made of them stay where they are.'
  return { title: `Remove ${what} from the library?`, message: `${goes}${stays} You can undo this for ten minutes.`, button: 'Remove' }
}

export const filters = {
  all: () => true,
  session: (book) => book.addedThisSession,
  audiobooks: (book) => book.created !== 'notCreated',
  toReview: (book) => book.review,
  notCreated: (book) => book.created === 'notCreated',
  noChapters: (book) => book.issues.includes('chapters'),
  missingBasics: (book) => book.issues.some((issue) => issue !== 'chapters'),
  incompleteDetails: (book) => book.detailsMissing.length > 0,
} satisfies Record<string, (book: BookSummary) => boolean>

export type Filter = keyof typeof filters

/// Letters as a search compares them: no case, no accents.
const plain = (text: string) => text.normalize('NFD').replace(/\p{M}/gu, '').toLowerCase()

/// The books a list shows: those in the filter that have every searched word.
export function shown(books: BookSummary[], filter: Filter, search: string): BookSummary[] {
  const words = plain(search).split(/\s+/).filter(Boolean)
  return books.filter((book) => {
    if (!filters[filter](book)) return false
    if (!words.length) return true
    const text = plain([book.title, book.author, book.narrator, book.series ?? ''].join(' '))
    return words.every((word) => text.includes(word))
  })
}

export function counts(books: BookSummary[]): Record<Filter, number> {
  const count = {} as Record<Filter, number>
  for (const name of Object.keys(filters) as Filter[]) count[name] = books.filter(filters[name]).length
  return count
}

export const groupings = {
  authors: { title: 'Authors', of: (book: BookSummary) => book.author, none: 'Unknown Author', people: true },
  series: { title: 'Series', of: (book: BookSummary) => book.series ?? '', none: 'Not in a Series', people: false },
  readers: { title: 'Readers', of: (book: BookSummary) => book.narrator, none: 'Unknown Reader', people: true },
}

export type Grouping = keyof typeof groupings

const order = new Intl.Collator(undefined, { numeric: true, sensitivity: 'base' })

/// A person's name as it is filed: surname first ("Oskari Vehmas" is "Vehmas Oskari",
/// "Pieter van Dalsum" is "van Dalsum Pieter"). Of several people the first counts;
/// "Vehmas, Oskari" is already filed. The Mac app's rule (LibraryBrowsing.filedName).
export function filedName(name: string): string {
  const people = name.split(/[,&;]/).map((one) => one.trim()).filter(Boolean)
  const first = people[0]
  if (!first) return name
  const words = first.split(' ').filter(Boolean)
  if (words.length === 1 && people.length === 2 && name.includes(',')) return `${first} ${people[1]}`
  if (words.length < 2) return first
  let start = words.length - 1
  while (start > 1 && /^\p{Ll}/u.test(words[start - 1]!)) start -= 1
  return [...words.slice(start), ...words.slice(0, start)].join(' ')
}

/// Under a heading: a series in its order first, then the other books by title.
function inSeriesOrder(a: BookSummary, b: BookSummary): number {
  const [seriesA, seriesB] = [a.series?.toLowerCase() ?? '', b.series?.toLowerCase() ?? '']
  if (seriesA !== seriesB) return !seriesA ? 1 : !seriesB ? -1 : seriesA < seriesB ? -1 : 1
  const place = (Number(a.seriesNumber) || 0) - (Number(b.seriesNumber) || 0)
  return place || order.compare(a.title || 'Untitled', b.title || 'Untitled')
}

/// The books under their headings as the Mac app lists them: A to Z with the unknown heading
/// last, people by surname, headings that differ only in case or accents as one.
export function grouped(books: BookSummary[], by: Grouping): { name: string; books: BookSummary[] }[] {
  const { of, none, people } = groupings[by]
  const groups = new Map<string, { name: string; books: BookSummary[] }>()
  for (const book of books) {
    const name = of(book).trim() || none
    const key = plain(name)
    const group = groups.get(key) ?? { name, books: [] }
    group.books.push(book)
    groups.set(key, group)
  }
  const filed = (name: string) => (people ? filedName(name) : name)
  return [...groups.values()]
    .sort((a, b) => (a.name === none ? 1 : b.name === none ? -1 : order.compare(filed(a.name), filed(b.name)) || order.compare(a.name, b.name)))
    .map((group) => ({ name: group.name, books: group.books.sort(inSeriesOrder) }))
}

/// A shift-click: everything from the anchor to the clicked one, in the order shown.
export function extend(order: string[], anchor: string, to: string): string[] {
  const from = order.indexOf(anchor), until = order.indexOf(to)
  if (from < 0 || until < 0) return until < 0 ? [] : [to]
  return order.slice(Math.min(from, until), Math.max(from, until) + 1)
}

export type Mark = 'done' | 'part' | 'next' | 'todo'

/// Which of a card's marks each next step belongs to.
const markOf: Record<BookAction['id'], number> = {
  details: 0, cover: 1, findChapters: 2, reviewChapters: 2, editChapters: 2, create: 3, updateDetails: 3, markComplete: 3, updateOriginals: 3,
}

/// A card's four marks, read from the book's checklist (whose lines are: title and author,
/// cover, the other details, chapters, discs when it has them, the audiobook).
export function steps(book: BookSummary): { name: string; glyph: string; state: Mark }[] {
  const lines = book.checklist
  const state = (...at: number[]): Mark => {
    const states = at.map((index) => lines.at(index)?.state ?? 'todo')
    if (states.every((one) => one === 'done')) return 'done'
    return states[0] === 'done' && states.includes('part') ? 'part' : 'todo'
  }
  const marks = [
    { name: 'Details', glyph: 'card', state: state(0, 2) },
    { name: 'Cover', glyph: 'image', state: state(1) },
    { name: 'Chapters', glyph: 'list', state: state(3) },
    { name: 'Audiobook', glyph: 'books', state: state(-1) },
  ]
  if (book.nextStep) marks[markOf[book.nextStep.id]]!.state = 'next'
  return marks
}
