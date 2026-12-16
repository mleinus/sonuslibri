import { describe, expect, it } from 'vitest'
import { shown } from './panel'
import type { Activity, PluginWork } from './types'

const work = (kind: Activity['kind'], more: Partial<Activity> = {}): Activity => ({ kind, title: 'Ripping “The Lantern Road”', step: 'Disc 2 of 11 · Track 14 of 18', fraction: 0.72, timeLeft: '6 min', canceled: false, resumable: true, ...more })
const plugin: PluginWork = { id: 'p1', name: 'Book Club Upload', text: 'Sending part 3 of 8', fraction: 0.37, canceled: false }
const heard = { words: 'Listening here · 40% · Myrskylyhty', fraction: 0.4, book: 'b1' }
const nothing = { rips: [], activity: null, plugins: [], heard: undefined }

describe('the status panel', () => {
  it("shows the server's own work first: a disc, a job, a book being listened to", () => {
    expect(shown(nothing)).toEqual({ main: undefined, aside: [] })
    expect(shown({ ...nothing, rips: [work('ripping')], heard }).main).toEqual({ kind: 'rip', icon: 'disc', title: 'Ripping “The Lantern Road”', step: '', timeLeft: '6 min', fraction: 0.72, about: 'Ripping “The Lantern Road”' })
    expect(shown({ ...nothing, activity: work('creating', { title: 'Creating', step: 'Part 1' }), heard }).main?.kind).toBe('activity')
    expect(shown({ ...nothing, heard }).main).toMatchObject({ kind: 'heard', title: heard.words, book: 'b1' })
  })

  it('says whom a disc is ripped for', () => {
    const { main, aside } = shown({ ...nothing, rips: [work('ripping', { askedBy: 'Studio Mac' })] })
    expect(main).toMatchObject({ kind: 'rip', title: 'Ripping for Studio Mac', step: 'Disc 2 of 11 · Track 14 of 18', timeLeft: '6 min', about: 'Ripping “The Lantern Road”' })
    expect(aside).toEqual([])
  })

  it("puts what others do beside the server's own work", () => {
    const { main, aside } = shown({ ...nothing, rips: [work('ripping', { askedBy: 'Studio Mac' })], plugins: [plugin], heard })
    expect(main?.kind).toBe('heard')
    expect(aside.map((one) => [one.kind, one.icon, one.title])).toEqual([['plugin', 'puzzle', 'Book Club Upload'], ['rip', 'disc', 'Ripping for Studio Mac']])
  })

  it('gives a plugin the panel when nothing else runs', () => {
    const { main, aside } = shown({ ...nothing, plugins: [plugin, { ...plugin, id: 'p2', name: 'Other', canceled: true }] })
    expect(main).toMatchObject({ kind: 'plugin', id: 'p1', title: 'Book Club Upload', step: 'Sending part 3 of 8', fraction: 0.37 })
    expect(aside).toMatchObject([{ id: 'p2', step: 'Stopping…', stopping: true }])
  })
})
