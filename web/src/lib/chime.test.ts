import { describe, expect, it } from 'vitest'
import { tones } from './chime'

describe('the sounds the engine asks for', () => {
  it('a known sound has its own notes, each a pitch and a length', () => {
    const done = tones('Glass')
    expect(done.length).toBeGreaterThan(0)
    for (const tone of done) expect(tone.hertz > 100 && tone.seconds > 0 && tone.seconds < 1).toBe(true)
    expect(tones('Basso')).not.toEqual(done)
  })

  it('a sound the page has no notes for is still heard', () => {
    expect(tones('Something New').length).toBeGreaterThan(0)
    expect(tones('')).toEqual([])
  })
})
