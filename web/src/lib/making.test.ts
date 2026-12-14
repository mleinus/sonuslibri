import { describe, expect, it } from 'vitest'
import { chosen, fileName, underWay, type AudioSettings, type QualityChoice } from './making'

const audio = (more: Partial<AudioSettings> = {}): AudioSettings => ({ preset: 'mono', encoder: 'aac', dataRate: 64000, channels: 1, sampleRate: 44100, passthrough: true, ...more })
const mono: QualityChoice = { id: 'mono', title: 'Mono', audio: { encoder: 'aac', dataRate: 64000, channels: 1, sampleRate: 44100 } }
const small: QualityChoice = { id: 'stereo-small', title: 'Stereo, Smaller Files', audio: { encoder: 'he-aac', dataRate: 48000, channels: 2, sampleRate: 44100 } }

describe('choosing a quality', () => {
  it("takes a fixed choice's numbers with its name, as the server checks them against it", () => {
    expect(chosen(audio(), small)).toEqual({ preset: 'stereo-small', encoder: 'he-aac', dataRate: 48000, channels: 2, sampleRate: 44100, passthrough: true })
  })

  it('keeps the numbers for Same as Source and Custom, which have none of their own', () => {
    expect(chosen(audio({ dataRate: 80000 }), { id: 'custom', title: 'Custom…' })).toEqual(audio({ preset: 'custom', dataRate: 80000 }))
    expect(chosen(audio(), { id: 'source', title: 'Same as Source' }).preset).toBe('source')
    expect(chosen(audio({ preset: 'custom' }), mono)).toEqual(audio())
  })
})

describe('what waits or runs on the server', () => {
  it('counts the job running, the imports, the books and files waiting and the books being listened to', () => {
    expect(underWay(null)).toBe(0)
    expect(underWay({ activity: { kind: 'creating' }, rips: [{}], queue: { adds: 2, waiting: ['a', 'b'], creating: ['c'] }, finding: { hearing: [{ book: 'd' }] } })).toBe(7)
    expect(underWay({ activity: null, rips: [], queue: { adds: 0, waiting: [], creating: [] }, finding: null })).toBe(0)
  })

  it("doesn't count the book being made twice", () => {
    expect(underWay({ activity: { kind: 'creating' }, rips: [], queue: { adds: 0, waiting: [], creating: ['c'] }, finding: null })).toBe(1)
  })
})

describe("a made file's name", () => {
  it('is the last part of its path on the server', () => {
    expect(fileName('/books/Aleksis Kivi/Seitsemän veljestä.m4b')).toBe('Seitsemän veljestä.m4b')
    expect(fileName('C:\\Books\\Kirja.m4b')).toBe('Kirja.m4b')
  })
})
