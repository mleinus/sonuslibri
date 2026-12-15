import { afterEach, describe, expect, it, vi } from 'vitest'
import { copyText } from './copy'

/// A field that notes being selected, as the page's token field.
function field() {
  const done: string[] = []
  return { done, input: { focus: () => done.push('focus'), select: () => done.push('select') } as unknown as HTMLInputElement }
}

describe('copying the token', () => {
  afterEach(() => vi.unstubAllGlobals())

  it('selects the field and copies it over plain http, where the clipboard API is kept from the page', async () => {
    const copied = vi.fn(() => true)
    vi.stubGlobal('isSecureContext', false)
    vi.stubGlobal('navigator', {})
    vi.stubGlobal('document', { execCommand: copied })
    const token = field()
    expect(await copyText('abc', token.input)).toBe(true)
    expect(token.done).toEqual(['focus', 'select'])
    expect(copied).toHaveBeenCalledWith('copy')
  })

  it('uses the clipboard API over https, and the field when the API refuses', async () => {
    const written: string[] = []
    vi.stubGlobal('isSecureContext', true)
    vi.stubGlobal('navigator', { clipboard: { writeText: async (text: string) => void written.push(text) } })
    vi.stubGlobal('document', { execCommand: () => false })
    const token = field()
    expect(await copyText('abc', token.input)).toBe(true)
    expect(written).toEqual(['abc'])
    expect(token.done).toEqual([])

    vi.stubGlobal('navigator', { clipboard: { writeText: async () => { throw new Error('not allowed') } } })
    vi.stubGlobal('document', { execCommand: () => true })
    expect(await copyText('abc', token.input)).toBe(true)
    expect(token.done).toEqual(['focus', 'select'])
  })

  it('says so when nothing could copy it', async () => {
    vi.stubGlobal('isSecureContext', false)
    vi.stubGlobal('navigator', {})
    vi.stubGlobal('document', { execCommand: () => { throw new Error('unsupported') } })
    expect(await copyText('abc', field().input)).toBe(false)
    expect(await copyText('abc', undefined)).toBe(false)
  })
})
