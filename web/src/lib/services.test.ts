import { describe, expect, it } from 'vitest'
import { drawn, said } from './services'

const shelf = { id: 'audiobookshelf', name: 'Audiobookshelf', standing: 'trouble' as const, words: 'Not answering', detail: 'It refused the connection', answering: false }
const now = new Date(2027, 0, 15, 14, 30)

describe('what a service\'s icon says', () => {
  it('says only its standing when there is no more to say', () => {
    expect(said({ ...shelf, standing: 'up', words: 'Connected', answering: true, lastSeen: now.toISOString() }, now, 'en-GB')).toBe('Connected')
    expect(said(shelf, now, 'en-GB')).toBe('Not answering')
  })

  it('says when one that doesn\'t answer was last seen, with the day when it wasn\'t today', () => {
    expect(said({ ...shelf, lastSeen: new Date(2027, 0, 15, 14, 20).toISOString() }, now, 'en-GB')).toBe('Not answering · last seen 14:20')
    expect(said({ ...shelf, lastSeen: new Date(2027, 0, 13, 9, 5).toISOString() }, now, 'en-GB')).toBe('Not answering · last seen 13 Jan, 09:05')
  })

  it('a service that answered what was wrong was seen, so no time is given', () => {
    expect(said({ ...shelf, words: 'It didn\'t accept the API token', answering: true, lastSeen: now.toISOString() }, now, 'en-GB')).toBe('It didn\'t accept the API token')
  })

  it('a Mac has its own icon, and its settings are where sharing is', () => {
    expect(drawn(shelf)).toEqual({ icon: 'book', settings: 'settings/services', checked: true })
    expect(drawn({ ...shelf, id: 'mac-1' })).toEqual({ icon: 'mac', settings: 'settings/access', checked: false })
    expect(drawn({ ...shelf, id: 'mac' })).toEqual({ icon: 'mac', settings: 'settings/access', checked: false })
  })
})
