import { describe, expect, it } from 'vitest'
import { query } from './api'

describe('a query for the server', () => {
  it('keeps spaces as spaces: the server reads a plus as a plus', () => {
    expect(query({ name: '01 Chapter One.mp3', folder: 'Ada Marsh - The Lantern Road' }))
      .toBe('name=01%20Chapter%20One.mp3&folder=Ada%20Marsh%20-%20The%20Lantern%20Road')
  })

  it('writes a plus, an ampersand and letters beyond ASCII so they come back as they were', () => {
    expect(query({ path: 'Rock + Roll & Co/Äänikirja' })).toBe('path=Rock%20%2B%20Roll%20%26%20Co%2F%C3%84%C3%A4nikirja')
  })
})
