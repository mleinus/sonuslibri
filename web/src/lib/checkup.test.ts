import { describe, expect, it } from 'vitest'
import { cures, type Finding } from './checkup'

const finding = (kind: Finding['kind'], more: Partial<Finding> = {}): Finding => ({ id: kind, kind, kindTitle: kind, explanation: '', books: ['b'], title: 'Kirja', detail: '', paths: ['/p'], canUpdateDetails: false, ...more })

describe('what can be done about a finding', () => {
  it('offers to find or drop missing files, shrink pictures, and throw leftovers away', () => {
    expect(cures(finding('missingFiles'))).toEqual(['locate', 'removeMissing'])
    expect(cures(finding('largePictures'))).toEqual(['shrink'])
    expect(cures(finding('leftovers'))).toEqual(['trash'])
  })

  it('updates the details of an audiobook that only they changed in, and makes it again otherwise', () => {
    expect(cures(finding('outOfDate', { canUpdateDetails: true }))).toEqual(['updateDetails', 'create'])
    expect(cures(finding('outOfDate'))).toEqual(['create'])
  })

  it('shows the import of a disc imported half way, and only the book for the rest', () => {
    expect(cures(finding('halfRipped', { discKey: 'k' }))).toEqual(['showImport'])
    expect(cures(finding('missingDiscs'))).toEqual([])
    expect(cures(finding('duplicates'))).toEqual([])
  })
})
