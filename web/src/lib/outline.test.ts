import { describe, expect, it } from 'vitest'
import { locate, nudge, outline, startOf } from './outline'
import type { Book } from './types'

const file = (id: string, duration: number, disc?: number) => ({ id, name: id, duration, disc })
const book = {
  id: 'b', metadata: {}, chapters: [
    { id: 'c1', name: 'One', files: [file('f1', 100, 1), file('f2', 50, 1)] },
    { id: 'c2', name: 'Two', files: [file('f3', 200, 1)] },
    { id: 'c3', name: 'Three', files: [file('f4', 300, 2)] },
  ],
} as unknown as Book

describe("a book's outline", () => {
  it('gives each chapter where it begins and how long it is', () => {
    expect(outline(book).map((row) => [row.chapter.id, row.start, row.seconds])).toEqual([['c1', 0, 150], ['c2', 150, 200], ['c3', 350, 300]])
  })

  it('says where a new disc begins, and nothing for a book without discs', () => {
    expect(outline(book).map((row) => row.disc)).toEqual([1, undefined, 2])
    const plain = { ...book, chapters: book.chapters.map((chapter) => ({ ...chapter, files: chapter.files.map((one) => ({ ...one, disc: undefined })) })) } as Book
    expect(outline(plain).every((row) => row.disc === undefined)).toBe(true)
  })

  it('finds the file playing at a moment of the book, and where a file begins', () => {
    expect(locate(book, 0)).toMatchObject({ file: 'f1', chapter: 'c1', offset: 0 })
    expect(locate(book, 120)).toMatchObject({ file: 'f2', chapter: 'c1', offset: 20 })
    expect(locate(book, 350)).toMatchObject({ file: 'f4', chapter: 'c3', offset: 0 })
    expect(locate(book, 9999)).toBeNull()
    expect(startOf(book, 'f3')).toBe(150)
    expect(startOf(book, 'c3')).toBe(350)
  })

  it('places a chapter cut from a longer file at its own stretch of that file', () => {
    // An M4B with its own chapter marks: three chapters, one file on disk.
    const piece = (id: string, clipStart: number, duration: number) => ({ id, name: id, duration, clipStart, storedName: 'Book.m4b' })
    const marked = {
      id: 'm', metadata: {}, chapters: [
        { id: 'a', name: 'A', files: [piece('p1', 0, 10)] },
        { id: 'b', name: 'B', files: [piece('p2', 10, 12)] },
        { id: 'c', name: 'C', files: [piece('p3', 22, 8)] },
      ],
    } as unknown as Book
    expect(locate(marked, 15)).toEqual({ file: 'p2', chapter: 'b', offset: 5, start: 10, ends: 22, inFile: 15, source: 'Book.m4b' })
    // Moved away from where it was cut, the chapter still plays its own stretch.
    const moved = { ...marked, chapters: [marked.chapters[2]!, marked.chapters[0]!, marked.chapters[1]!] } as Book
    expect(locate(moved, 3)).toMatchObject({ file: 'p3', offset: 3, start: 0, ends: 8, inFile: 25 })
    expect(locate(moved, 8)).toMatchObject({ file: 'p1', offset: 0, start: 8, ends: 18, inFile: 0 })
  })

  it('places a whole file from its own start', () => {
    expect(locate(book, 120)).toEqual({ file: 'f2', chapter: 'c1', offset: 20, start: 100, ends: 150, inFile: 20, source: 'f2' })
  })
})

describe('moving chapters by a step', () => {
  const order = ['a', 'b', 'c', 'd']
  it('gives the place before which they go, counted in the list as it is', () => {
    expect(nudge(order, new Set(['b']), -1)).toBe(0)
    expect(nudge(order, new Set(['b']), 1)).toBe(3)
    expect(nudge(order, new Set(['b', 'c']), 1)).toBe(4)
    expect(nudge(order, new Set(['c', 'd']), -1)).toBe(1)
  })

  it('has nowhere to go at the ends, or with nothing picked', () => {
    expect(nudge(order, new Set(['a']), -1)).toBeNull()
    expect(nudge(order, new Set(['d']), 1)).toBeNull()
    expect(nudge(order, new Set(), 1)).toBeNull()
  })
})
