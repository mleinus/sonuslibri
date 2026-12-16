import { describe, expect, it } from 'vitest'
import { hearingOf, namesAfter, skippedAfter, type FindingView, type Heading } from './review'

const heading = (id: string, more: Partial<Heading> = {}): Heading => ({ id, title: id, start: 0, heard: id, skipped: false, ...more })
const finding = (more: Partial<FindingView> = {}): FindingView => ({ canListen: true, review: [], hearing: [], found: [], lookingUp: [], ...more })

describe('changing the headings heard', () => {
  it('sends the whole set of the ones left out, as the server replaces it', () => {
    const headings = [heading('a', { skipped: true }), heading('b'), heading('c')]
    expect(skippedAfter(headings, 'b', true)).toEqual(['a', 'b'])
    expect(skippedAfter(headings, 'a', false)).toEqual([])
  })

  it('sends every name given, without the ones emptied', () => {
    const headings = [heading('a', { name: 'Alku' }), heading('b'), heading('c', { name: 'Loppu' })]
    expect(namesAfter(headings, 'b', ' Keskellä ')).toEqual({ a: 'Alku', b: 'Keskellä', c: 'Loppu' })
    expect(namesAfter(headings, 'a', '')).toEqual({ c: 'Loppu' })
  })
})

describe('whether a book is being listened to', () => {
  it('says how far it is, or that it waits its turn', () => {
    const view = finding({ hearing: [{ book: 'a', fraction: 0.4, now: true }, { book: 'b', now: false }] })
    expect(hearingOf(view, 'a')).toBe('Listening for chapters · 40%')
    expect(hearingOf(view, 'b')).toBe('Waiting to be listened to')
    expect(hearingOf(view, 'c')).toBeNull()
    expect(hearingOf(null, 'a')).toBeNull()
  })

  it('says where a book is heard when a Mac has a part in it', () => {
    const hearing = [{ book: 'a', fraction: 0.4, now: true }, { book: 'b', now: false }]
    expect(hearingOf(finding({ hearing, place: 'Listening on your Mac' }), 'a')).toBe('Listening on your Mac · 40%')
    expect(hearingOf(finding({ hearing, place: 'Waiting for your Mac' }), 'b')).toBe('Waiting to be listened to')
  })
})
