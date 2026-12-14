import { describe, expect, it } from 'vitest'
import { blocked, setupSteps } from './setup'
import type { Folder, SetupView } from './types'

const view = (steps: SetupView['steps'], access: SetupView['access'], folders: Partial<Folder>[] = []): SetupView => ({
  done: false, steps,
  tools: { tools: [], locked: null },
  drives: { drives: [], locked: null, connected: [] },
  folders: { folders: folders.map((one) => ({ id: 'library', label: 'Library', path: '/data', fixed: true, mustWrite: true, canWrite: true, why: null, ...one })), account: 'user 99', locked: null },
  access,
})

describe('the steps of setup', () => {
  it('begin with who may use the page while that is undecided', () => {
    const steps = setupSteps(view(['tools', 'drives', 'folders', 'access'], { needed: true, choice: null, note: null }))
    expect(steps).toEqual(['access', 'tools', 'drives', 'folders'])
  })

  it('leave that out once it is chosen, or when only this computer is answered', () => {
    expect(setupSteps(view(['tools', 'drives', 'folders', 'access'], { needed: true, choice: 'password', note: null }))).toEqual(['tools', 'drives', 'folders'])
    expect(setupSteps(view(['tools', 'drives', 'folders'], { needed: false, choice: null, note: null }))).toEqual(['tools', 'drives', 'folders'])
  })

  it('cannot be finished while a folder that must be written cannot be', () => {
    const access = { needed: false, choice: null, note: null }
    expect(blocked(view(['folders'], access, [{ canWrite: false }]))).toBe(true)
    expect(blocked(view(['folders'], access, [{ canWrite: false, mustWrite: false }, {}]))).toBe(false)
  })
})
