import { describe, expect, it } from 'vitest'
import { discDots, sessionDots, discStage, doubtNote, doubtsOf, doubtText, headline, trackStart, type DiscSession, type DiscsView } from './discs'
import { outline } from './outline'
import type { Book, TrackCheck } from './types'

const session = (more: Partial<DiscSession> = {}): DiscSession => ({
  disc: 'Audio CD', tracks: [], working: false, matches: [], target: 'new', title: '', author: '', narrator: '', number: 1, discCount: '', discLabel: '',
  editions: [], findingEditions: false, hasCover: false, lossless: false, asSingleFile: false, music: false, unattended: false, importing: false,
  canImport: true, askAgain: false, askAgainText: '', ...more,
})
const discs = (more: Partial<DiscsView> = {}): DiscsView => ({ drives: [], session: null, set: null, waiting: [], lines: null, ...more })

describe('what the Import CD view shows', () => {
  it('is that there is no drive, an empty drive, a disc found, or a disc being imported', () => {
    expect(discStage(discs(), [])).toBe('noDrive')
    expect(discStage(discs({ drives: [{ name: 'Drive', note: '' }] }), [])).toBe('empty')
    expect(discStage(discs({ drives: [{ name: 'Drive', note: '' }], session: session() }), [])).toBe('found')
    expect(discStage(discs({ drives: [{ name: 'Drive', note: '' }], session: session({ importing: true }) }), [])).toBe('importing')
  })

  it("is an empty drive when the server has a drive the state doesn't name", () => {
    expect(discStage(discs(), [], true)).toBe('empty')
    expect(discStage(discs(), [], false)).toBe('noDrive')
  })

  it('is importing while a rip runs, even with the disc out of the drive', () => {
    const rip = { kind: 'ripping' as const, title: 'Importing', step: '', canceled: false, resumable: false, discKey: 'k' }
    expect(discStage(discs({ drives: [{ name: 'Drive', note: '' }] }), [rip])).toBe('importing')
  })
})

describe("a disc's headline", () => {
  it('names the book and the disc in its set', () => {
    expect(headline(session({ title: 'Myrskylyhty', number: 2, discCount: '11' }))).toBe('Myrskylyhty, disc 2 of 11')
    expect(headline(session({ title: 'Myrskylyhty', number: 1, discCount: '1' }))).toBe('Myrskylyhty')
    expect(headline(session({ title: 'Myrskylyhty', number: 3, discCount: '' }))).toBe('Myrskylyhty, disc 3')
  })

  it("falls back to the disc's own name", () => {
    expect(headline(session({ disc: 'Audio CD' }))).toBe('Audio CD')
  })

  it('shows every disc of a set: those in, the one being read, those to come', () => {
    expect(discDots(4, [1, 3], [2])).toEqual([
      { number: 1, state: 'done' }, { number: 2, state: 'now' }, { number: 3, state: 'done' }, { number: 4, state: 'todo' },
    ])
  })

  it('a disc being read again counts as being read, not as in', () => {
    expect(discDots(2, [1, 2], [2]).map((dot) => dot.state)).toEqual(['done', 'now'])
  })

  it('a set of unknown size shows only the discs known of, and none means no row', () => {
    expect(discDots(null, [2], [5]).map((dot) => dot.number)).toEqual([2, 5])
    expect(discDots(null, [], [])).toEqual([])
    // A disc for a book that has discs already: they show before the import starts.
    const forBook = { number: 5, discCount: '6', done: [1, 2, 3, 4], ripping: [] } as unknown as DiscSession
    expect(sessionDots(forBook).map((dot) => dot.state)).toEqual(['done', 'done', 'done', 'done', 'now', 'todo'])
    // Importing a disc again: it is the one in the drive, not one of those done.
    expect(sessionDots({ ...forBook, number: 2 }).map((dot) => dot.state)).toEqual(['done', 'now', 'done', 'done', 'todo', 'todo'])
    expect(sessionDots({ number: 1, discCount: '' } as unknown as DiscSession)).toEqual([{ number: 1, state: 'now' }])
    expect(discDots(3, [7], []).length).toBe(7)
  })

  it('a count no set could have draws no more dots than a set can', () => {
    expect(discDots(1e9, [], [1]).length).toBe(999)
    expect(discDots(2.5, [], []).length).toBe(0)
    expect(discDots(Infinity, [], [4e9]).length).toBe(0)
  })
})

describe("a disc's tracks in doubt", () => {
  const neither: TrackCheck = {
    track: 2, found: [], severe: false, carefully: true,
    services: [{ service: 'AccurateRip', verdict: 'differs' }, { service: 'CUETools', verdict: 'differs' }],
  }
  const short: TrackCheck = { track: 3, found: ['0:02 shorter than on the disc'], severe: true, carefully: false, services: [{ service: 'AccurateRip', verdict: 'unknown' }] }
  const file = (id: string, track: number | undefined, duration = 60) => ({ id, name: id, duration, disc: 1, track })
  const book = {
    id: 'b', metadata: {}, buildOptions: {},
    chapters: [
      { id: 'c1', name: 'Track 1', files: [file('f1', 1)] },
      { id: 'c2', name: 'Tracks 2 and 3', files: [file('f2', 2), file('f3', 3, 30)] },
      { id: 'c3', name: 'Track 4', files: [file('f4', 4)] },
    ],
    discChecks: { 1: { level: 'severe', notes: ['long'], tracks: [neither, short] } },
  } as unknown as Book

  it('are counted beside the light; a disc checked before says its first note', () => {
    expect(doubtNote(book.discChecks?.[1])).toBe('2 may have errors')
    expect(doubtNote({ level: 'minor', notes: ['Track 3 doesn\'t match AccurateRip'] })).toBe("Track 3 doesn't match AccurateRip")
    expect(doubtNote({ level: 'good', notes: [] })).toBe('')
  })

  it('say which databases disagree and what the reading found', () => {
    expect(doubtText(neither)).toBe("Doesn't match AccurateRip or CUETools")
    expect(doubtText(short)).toBe('0:02 shorter than on the disc')
  })

  it('mark the chapters that hold them', () => {
    expect(doubtsOf(book, book.chapters[1]!).map((one) => one.track)).toEqual([2, 3])
    expect(doubtsOf(book, book.chapters[0]!)).toEqual([])
  })

  it('are listened to from where they begin', () => {
    const rows = outline(book)
    expect(trackStart(rows, 1, 3)).toEqual({ row: rows[1], at: 120, seconds: 30 })
    expect(trackStart(rows, 1, 9)).toBeUndefined()
  })
})
