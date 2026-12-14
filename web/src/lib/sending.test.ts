import { describe, expect, it } from 'vitest'
import { batchId, placed, sendable } from './sending'

const file = (name: string, size = 10, path = '') => ({ file: { name, size } as File, path })

describe('what is sent from this computer', () => {
  it('keeps the folders a file was in, and not the name twice', () => {
    expect(placed('Book/CD 1/01.mp3')).toEqual({ folder: 'Book/CD 1', name: '01.mp3' })
    expect(placed('01.mp3')).toEqual({ folder: '', name: '01.mp3' })
    expect(placed('/Book/01.mp3')).toEqual({ folder: 'Book', name: '01.mp3' })
  })

  it('is only what the server takes: by ending, not hidden, not over the limit', () => {
    const can = { kinds: ['cue', 'mp3'], largest: 100 }
    const picked = [file('a.MP3'), file('notes.txt'), file('.hidden.mp3'), file('big.mp3', 101), file('disc.cue', 5, 'Book/disc.cue')]
    const { send, left } = sendable(picked, can)
    expect(send.map((one) => one.name)).toEqual(['a.MP3', 'disc.cue'])
    expect(send[1]?.folder).toBe('Book')
    expect(left).toEqual({ other: 2, large: 1 })
  })

  it('names a batch by an id made without the secure-page-only maker', () => {
    // A home server is reached over plain http, where crypto.randomUUID does not exist.
    const id = batchId()
    expect(id).toMatch(/^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/)
    expect(batchId()).not.toBe(id)
  })
})
