import { describe, expect, it } from 'vitest'
import type { Picked } from './found'

const picked = (id: string, source: string, offers: string[], title = 'Kirja'): Picked => ({
  result: { id, source, title, author: 'Kirjailija', genres: [], description: '', recordings: [] }, chapters: [], chapterCount: 0, chapterUse: 'keep', offers,
})

describe('names shown as chips', () => {
  it('are shown once each, whatever their case, as a catalogue may give one twice', async () => {
    const { once } = await import('./found')
    expect(once(['Fiction', 'Fiction', 'Finnish', 'fiction', 'Specimens'])).toEqual(['Fiction', 'Finnish', 'Specimens'])
  })
})

describe('Fetch Metadata', async () => {
  const { apart, chapterNote, leftOutNote, recordingLabel, resolved, short, sourceNames } = await import('./found')
  const { longDuration } = await import('./format')
  const found = (picked: Picked[], take: Record<string, string>) => ({ picked, take, missing: [], ours: [], duration: 0 })

  it('says why the same book in other catalogues was left unticked, as the Mac does', () => {
    expect(leftOutNote(['Open Library'])).toBe('Open Library has this book too, with nothing yours is missing; tick it to use it anyway.')
    expect(leftOutNote(['Open Library', 'Finna'])).toBe('Open Library and Finna have this book too, with nothing yours is missing; tick one to use it anyway.')
  })

  it('takes each detail from the choice made while it still applies, else from the suggestion', () => {
    const two = found([picked('a', 'Finna', ['Title', 'Genres']), picked('b', 'Kirjasampo', ['Title', 'Genres'])], { Title: 'a', Genres: 'all' })
    expect(resolved('Title', two, {})).toBe('a')
    expect(resolved('Title', two, { Title: 'b' })).toBe('b')
    expect(resolved('Title', two, { Title: 'keep' })).toBeNull()
    expect(resolved('Title', two, { Title: 'gone' }), 'a book unticked since').toBe('a')
    expect(resolved('Year', two, {}), 'nothing has it').toBeNull()
    const one = found([picked('a', 'Finna', ['Genres'])], { Genres: 'a' })
    expect(resolved('Genres', one, { Genres: 'all' }), 'all of one book is that book').toBe('a')
  })

  it('writes values, gaps and lengths as the Mac does', () => {
    expect(short('Pitkä\nkuvaus  joka jatkuu', 12)).toBe('Pitkä kuvaus…')
    expect([apart(0.2), apart(3.4), apart(-72)]).toEqual(['same', '+3 s', '−1:12'])
    expect([longDuration(3723), longDuration(60), longDuration(0)]).toEqual(['1 hour, 2 minutes, 3 seconds', '1 minute', '0 seconds'])
    expect(recordingLabel({ id: 'r', narrators: ['Lasse Kuusela'], minutes: 690, year: 2004, publisher: '', chapterCount: 24 })).toBe('Lasse Kuusela · 11 h 30 min · 2004 · 24 chapters')
    expect(recordingLabel({ id: 'r', narrators: [], publisher: '', chapterCount: 0 })).toBe('Unknown narrator')
    expect(sourceNames(['Finna', 'AudioSilo', 'Finna', 'Kirjasampo'])).toBe('Finna, AudioSilo, and Kirjasampo')
  })

  it('says what a chapter list does to the book', () => {
    const list = [{ title: 'Alku', start: 0, duration: 600 }, { title: 'Loppu', start: 600, duration: 600 }]
    expect(chapterNote(list, 2, 1200, false, false)).toBe('Your chapters stay as they are.')
    expect(chapterNote(list, 2, 1200, false, true)).toBe('Your 2 chapters keep their times and get these names, in order.')
    expect(chapterNote(list, 5, 1200, false, true)).toBe('You have 5 chapters and the list has 2; names are used in order as far as they go.')
    expect(chapterNote(list, 2, 1210, true, true)).toBe('2 chapters. The book is split at their times, cutting files where a chapter starts inside one. This recording is 20 minutes; your files are 20 minutes, 10 seconds.')
    expect(chapterNote(list, 3, 1200, true, false)).toContain('The chapters are numbered.')
    expect(chapterNote(list, 2, 3000, true, true)).toContain('The lengths differ')
    expect(chapterNote(list, 0, 0, true, true)).toBe('Add the files first: the book is split into chapters at the listed times.')
  })
})
