import { describe, expect, it } from 'vitest'
import { counts, extend, filedName, filters, grouped, removalQuestion, shown, steps } from './books'
import type { BookSummary } from './types'

const book = (id: string, more: Partial<BookSummary> = {}): BookSummary => ({
  id, title: id, author: 'Aleksis Kivi', narrator: '', chapters: 2, seconds: 60, created: 'notCreated', queued: false, creating: false,
  issues: [], detailsMissing: [], checklist: [], chapterText: '', addedThisSession: false, review: false, genres: [], discs: 0, ...more,
})

describe('removing books', () => {
  it('asks first, naming the book and what goes and what stays', () => {
    const one = removalQuestion([book('a', { title: 'Myrskylyhty' })], 1)
    expect(one.title).toBe('Remove “Myrskylyhty” from the library?')
    expect(one.message).toBe('Its audio in the library is deleted. The audiobook made of it stays where it is. You can undo this for ten minutes.')
    expect(one.button).toBe('Remove')
    const several = removalQuestion([book('a'), book('b'), book('c')], 0)
    expect(several.title).toBe('Remove 3 books from the library?')
    expect(several.message).toBe('Their audio in the library is deleted. You can undo this for ten minutes.')
    expect(removalQuestion([book('a', { title: '' })], 0).title).toBe('Remove “Untitled” from the library?')
    expect(removalQuestion([book('a'), book('b')], 2).message).toContain('The audiobooks made of them stay where they are.')
  })
})

describe('the sidebar lists', () => {
  const books = [
    book('a', { addedThisSession: true, issues: ['cover'] }),
    book('b', { created: 'upToDate', detailsMissing: ['Year'] }),
    book('c', { review: true, issues: ['chapters'] }),
    book('d', { created: 'detailsChanged' }),
  ]
  const ids = (filter: keyof typeof filters) => shown(books, filter, '').map((b) => b.id)

  it('are the Mac app’s', () => {
    expect(ids('all')).toEqual(['a', 'b', 'c', 'd'])
    expect(ids('session')).toEqual(['a'])
    expect(ids('audiobooks')).toEqual(['b', 'd'])
    expect(ids('toReview')).toEqual(['c'])
    expect(ids('notCreated')).toEqual(['a', 'c'])
    expect(ids('noChapters')).toEqual(['c'])
    expect(ids('missingBasics')).toEqual(['a'])
    expect(ids('incompleteDetails')).toEqual(['b'])
  })

  it('are counted', () => {
    expect(counts(books)).toMatchObject({ all: 4, session: 1, audiobooks: 2, toReview: 1, noChapters: 1 })
  })

  it('are narrowed by a search of title, author, reader and series, whatever the case or accents', () => {
    const more = [book('Seitsemän veljestä'), book('x', { narrator: 'Lasse Kuusela' }), book('y', { series: 'Koskinen' }), book('z', { author: 'Väinö Linna' })]
    const found = (search: string) => shown(more, 'all', search).map((b) => b.id)
    expect(found('seitseman')).toEqual(['Seitsemän veljestä'])
    expect(found('KUUSELA')).toEqual(['x'])
    expect(found('koski')).toEqual(['y'])
    expect(found('vaino linna')).toEqual(['z'])
    expect(found('  ')).toHaveLength(4)
  })
})

describe('grouping', () => {
  const books = [book('1', { author: 'Väinö Linna' }), book('2', { author: '' }), book('3'), book('4', { author: 'Väinö Linna', series: 'Pohjantähti', narrator: 'Veikko Sinisalo' })]

  it('by author is by surname, the nameless last', () => {
    const more = [...books, book('5', { author: 'Oskari Vehmas' })]
    expect(grouped(more, 'authors').map((g) => [g.name, g.books.map((b) => b.id)])).toEqual([
      ['Aleksis Kivi', ['3']], ['Väinö Linna', ['4', '1']], ['Oskari Vehmas', ['5']], ['Unknown Author', ['2']],
    ])
  })

  it('files people as the Mac app does', () => {
    expect(filedName('Oskari Vehmas')).toBe('Vehmas Oskari')
    expect(filedName('Ursula K. Le Guin')).toBe('Guin Ursula K. Le')
    expect(filedName('Pieter van Dalsum')).toBe('van Dalsum Pieter')
    expect(filedName('Vehmas, Oskari')).toBe('Vehmas Oskari')
    expect(filedName('A Aalto & B Berg')).toBe('Aalto A')
  })

  it('by series and by reader keep the rest together, headings alike but for case being one', () => {
    expect(grouped(books, 'series').map((g) => g.name)).toEqual(['Pohjantähti', 'Not in a Series'])
    expect(grouped(books, 'readers').map((g) => g.name)).toEqual(['Veikko Sinisalo', 'Unknown Reader'])
    expect(grouped([book('a', { series: 'The Far Reach' }), book('b', { series: 'the far reach' })], 'series')).toHaveLength(1)
  })

  it('has a series in its order under a heading, then the other titles', () => {
    const shelf = [book('Zeta'), book('s10', { series: 'Koskinen', seriesNumber: '10' }), book('s2', { series: 'Koskinen', seriesNumber: '2' }), book('Alfa')]
    expect(grouped(shelf, 'authors')[0]?.books.map((b) => b.id)).toEqual(['s2', 's10', 'Alfa', 'Zeta'])
  })
})

describe('selecting a run', () => {
  it('takes everything between the anchor and the click, either way', () => {
    expect(extend(['a', 'b', 'c', 'd'], 'b', 'd')).toEqual(['b', 'c', 'd'])
    expect(extend(['a', 'b', 'c', 'd'], 'c', 'a')).toEqual(['a', 'b', 'c'])
    expect(extend(['a', 'b'], 'gone', 'b')).toEqual(['b'])
  })
})

describe('a card’s four marks', () => {
  const line = (state: BookSummary['checklist'][number]['state']) => ({ state, text: '' })

  it('read the checklist: details, cover, chapters, audiobook', () => {
    const lines = [line('done'), line('attention'), line('part'), line('todo'), line('done'), line('todo')]
    const marks = steps(book('a', { checklist: lines, nextStep: { id: 'cover', title: 'Choose Cover…' } }))
    expect(marks.map((mark) => mark.state)).toEqual(['part', 'next', 'todo', 'todo'])
    expect(marks.map((mark) => mark.name)).toEqual(['Details', 'Cover', 'Chapters', 'Audiobook'])
  })

  it('are all done for a finished book, and none for one the server said nothing of', () => {
    const done = steps(book('a', { checklist: [line('done'), line('done'), line('done'), line('done'), line('done')] }))
    expect(done.every((mark) => mark.state === 'done')).toBe(true)
    expect(steps(book('b')).map((mark) => mark.state)).toEqual(['todo', 'todo', 'todo', 'todo'])
  })
})
