import { describe, expect, it } from 'vitest'
import { afterError, apply, refresh, type Known } from './events'
import { clock, counted, size } from './format'
import type { BookSummary, BookView, StateView } from './types'

const summary = (id: string): BookSummary => ({ id, title: id, author: '', narrator: '', chapters: 1, seconds: 60, created: 'notCreated', queued: false, creating: false, issues: [], detailsMissing: [], checklist: [], chapterText: '', addedThisSession: false, review: false, genres: [], discs: 0 })
const state = (revision: number, ids: string[]): StateView => ({
  revision, library: { name: 'Library', books: ids.map(summary) }, activity: null, rips: [], plugins: [],
  queue: { paused: false, adds: 0, waiting: [], creating: [] }, status: null, alert: null,
  canUndo: false, canRedo: false, questions: [], discs: { drives: [], session: null, set: null, waiting: [], lines: null }, finding: null, services: [], update: null,
})
const view = (id: string): BookView => ({ book: { id, metadata: { title: id, author: '', narratedBy: '', genre: '', description: '' }, chapters: [], buildOptions: { audio: { preset: 'mono', encoder: 'aac', dataRate: 64000, channels: 1, sampleRate: 44100, passthrough: true }, format: 'm4b', partStyle: 'files' } }, created: 'notCreated', seconds: 60, parts: [], audio: '', estimatedBytes: 0, sources: [] })
const fresh = (): Known => ({ state: null, books: new Map() })

describe('events from the server', () => {
  it('hello is the whole truth', () => {
    const known = fresh()
    known.books.set('gone', view('gone'))
    expect(apply(known, 'hello', state(7, ['a']) as never)).toBe(true)
    expect(known.state?.revision).toBe(7)
    expect([...known.books.keys()]).toEqual([])
  })

  it('a slice replaces its part and moves the revision on', () => {
    const known: Known = { state: state(7, ['a']), books: new Map() }
    apply(known, 'queue', { revision: 8, queue: { paused: true, adds: 0, waiting: ['a'], creating: [] } })
    expect(known.state?.queue.paused).toBe(true)
    expect(known.state?.revision).toBe(8)
    expect(known.state?.library.books.length).toBe(1)
  })

  it('how the services are doing is a slice too', () => {
    const known: Known = { state: state(1, []), books: new Map() }
    const shelf = { id: 'audiobookshelf', name: 'Audiobookshelf', standing: 'up', words: 'Connected', detail: '' }
    expect(apply(known, 'services', { revision: 2, services: [shelf] })).toBe(true)
    expect(known.state?.services).toEqual([shelf])
  })

  it('a newer version is told, and taken back when checking is turned off', () => {
    const known: Known = { state: state(1, []), books: new Map() }
    const update = { version: '2.2 (43)', page: 'https://github.com/mleinus/sonuslibri/releases' }
    expect(apply(known, 'update', { revision: 2, update })).toBe(true)
    expect(known.state?.update).toEqual(update)
    apply(known, 'update', { revision: 3, update: null })
    expect(known.state?.update).toBeNull()
  })

  it('an event older than what is known changes nothing', () => {
    const known: Known = { state: state(9, ['a']), books: new Map() }
    expect(apply(known, 'status', { revision: 8, status: { text: 'old', files: [] } })).toBe(false)
    expect(known.state?.status).toBeNull()
  })

  it('undo arrives under another name than the state keeps it', () => {
    const known: Known = { state: state(1, []), books: new Map() }
    apply(known, 'undo', { revision: 2, undo: { canUndo: true, canRedo: false } })
    expect(known.state?.canUndo).toBe(true)
  })

  it('a book event keeps the book in full, and the list losing it drops it', () => {
    const known: Known = { state: state(1, ['a', 'b']), books: new Map() }
    apply(known, 'book', { revision: 2, id: 'a', ...view('a') })
    expect(known.books.get('a')?.seconds).toBe(60)
    expect(known.books.get('a')).not.toHaveProperty('revision')
    apply(known, 'library', { revision: 3, library: { name: 'Library', books: [summary('b')] } })
    expect(known.books.has('a')).toBe(false)
  })

  it('after a new hello the books known in full are asked for again', async () => {
    const known: Known = { state: state(7, ['a', 'b']), books: new Map([['a', view('a')], ['b', view('b')]]) }
    const newer = { ...view('a'), seconds: 99 }
    const asked: string[] = []
    await refresh(known, async (id) => {
      asked.push(id)
      if (id === 'b') throw new Error('gone')
      return newer
    })
    expect(asked).toEqual(['a', 'b'])
    expect(known.books.get('a')?.seconds).toBe(99)
    expect(known.books.has('b')).toBe(false)
  })

  it('a book the page let go of while it was asked for stays let go', async () => {
    const known: Known = { state: state(7, ['a']), books: new Map([['a', view('a')]]) }
    await refresh(known, async () => {
      known.books.delete('a')
      return view('a')
    })
    expect(known.books.has('a')).toBe(false)
  })

  it('a stream the browser gave up on is opened again, unless the page must sign in', () => {
    expect(afterError(false, 'library')).toBe('wait')
    expect(afterError(true, 'library')).toBe('reopen')
    expect(afterError(true, null)).toBe('reopen')
    expect(afterError(true, 'signIn')).toBe('leave')
    expect(afterError(false, 'setup')).toBe('leave')
  })

  it('nothing is taken before hello, and sounds change nothing', () => {
    const known = fresh()
    expect(apply(known, 'queue', { revision: 1, queue: {} })).toBe(false)
    known.state = state(1, [])
    expect(apply(known, 'sound', { name: 'Short Chime' })).toBe(false)
  })
})

describe('words', () => {
  it('writes lengths as the Mac app does', () => {
    expect(clock(9930)).toBe('2:45:30')
    expect(clock(291)).toBe('4:51')
    expect(clock(7)).toBe('0:07')
    expect(clock(3600)).toBe('1:00:00')
    expect(clock(-3)).toBe('0:00')
  })
  it('writes sizes roughly, as an estimate is', () => {
    expect(size(280_400_000)).toBe('280 MB')
    expect(size(1_540_000_000)).toBe('1.5 GB')
    expect(size(900_000)).toBe('1 MB')
  })
  it('counts', () => {
    expect(counted(1, 'chapter')).toBe('1 chapter')
    expect(counted(24, 'chapter')).toBe('24 chapters')
  })
})
