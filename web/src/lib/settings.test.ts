import { describe, expect, it } from 'vitest'
import { control, features, sectionsWithPlugins, seenAt, writable, type Plugin, type Section, type Setting } from './settings'

const setting = (kind: string, more: Partial<Setting> = {}): Setting => ({ key: 'k', kind, label: 'L', help: '', value: null, ...more })

describe('the control a setting is drawn with', () => {
  it('follows its kind', () => {
    const drawn = (kind: string) => control(setting(kind))
    expect(['toggle', 'choice', 'set', 'colour', 'path', 'list'].map(drawn)).toEqual(['switch', 'select', 'checks', 'colour', 'text', 'tags'])
    expect(['number', 'text', 'pattern', 'secret', 'library', 'offsets', 'services'].map(drawn)).toEqual(['number', 'text', 'pattern', 'secret', 'library', 'offsets', 'services'])
  })

  it('is a plain line for what is set elsewhere or not known to this page', () => {
    expect(control(setting('custom', { locked: true, why: 'This one is set in the Mac app.' }))).toBe('fixed')
    expect(control(setting('something-newer'))).toBe('fixed')
  })

  it('is never writable when locked', () => {
    for (const kind of ['toggle', 'choice', 'set', 'colour', 'path', 'list', 'number', 'text', 'pattern', 'secret', 'library', 'offsets', 'services']) {
      expect(writable(setting(kind, { locked: true, why: 'Set a password first.' }))).toBe(false)
      expect(writable(setting(kind))).toBe(true)
    }
    expect(writable(setting('custom'))).toBe(false)
  })
})

describe('where plugins are shown', () => {
  const section = (id: string): Section => ({ id, title: id, groups: [] })
  const plugin = (id: string, where: string): Plugin =>
    ({ id, name: id, summary: '', about: '', version: '1', author: '', section: where, on: true, settings: [] })

  it('puts each under its section, in the sections’ order', () => {
    const shown = sectionsWithPlugins([section('general'), section('services'), section('tools')], [plugin('plex', 'services'), plugin('tags', 'general'), plugin('abs', 'services')])
    expect(shown.map((one) => [one.id, one.plugins.map((p) => p.id)])).toEqual([['general', ['tags']], ['services', ['plex', 'abs']], ['tools', []]])
  })
})

describe('Services', () => {
  const plugin = (id: string, added?: boolean): Plugin => ({ id, name: id, summary: '', about: '', version: '1.0.0', author: '', section: 'services', on: false, settings: [], ...(added === undefined ? {} : { added }) })

  it('shows the services added and the features that are not services, and offers the rest', () => {
    const shown = features([plugin('speech-command'), plugin('audiobookshelf', true), plugin('plex', false), plugin('jellyfin', false)])
    expect(shown.added.map((one) => one.id)).toEqual(['audiobookshelf'])
    expect(shown.addable.map((one) => one.id)).toEqual(['plex', 'jellyfin'])
    expect(shown.others.map((one) => one.id)).toEqual(['speech-command'])
    expect(shown.services).toBe(3)
  })

  it('has nothing to add where there are no services', () => {
    expect(features([plugin('audiosilo')])).toEqual({ added: [], addable: [], others: [plugin('audiosilo')], services: 0 })
  })
})

describe('when someone was turned away', () => {
  const now = new Date(2026, 11, 15, 20, 5)
  const at = (date: Date) => date.toLocaleTimeString(undefined, { hour: '2-digit', minute: '2-digit' })
  it('says the day in words when it is near, and the visits when more than one', () => {
    const today = new Date(2026, 11, 15, 18, 42)
    expect(seenAt({ address: '100.101.4.7', last: today.toISOString(), times: 3 }, now)).toBe(`Today ${at(today)}, 3 times`)
    const yesterday = new Date(2026, 11, 14, 23, 59)
    expect(seenAt({ address: '100.101.4.7', last: yesterday.toISOString(), times: 1 }, now)).toBe(`Yesterday ${at(yesterday)}`)
  })
  it('gives the date when it is further back', () => {
    const before = new Date(2026, 11, 2, 9, 0)
    const said = seenAt({ address: '100.101.4.7', last: before.toISOString(), times: 2 }, now)
    expect(said.startsWith('Today') || said.startsWith('Yesterday')).toBe(false)
    expect(said.endsWith(`${at(before)}, 2 times`)).toBe(true)
  })
})
