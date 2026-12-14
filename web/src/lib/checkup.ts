/// Something Check Library found.
export interface Finding {
  id: string
  kind: 'missingFiles' | 'halfRipped' | 'missingDiscs' | 'duplicates' | 'outOfDate' | 'largePictures' | 'leftovers'
  kindTitle: string
  explanation: string
  books: string[]
  title: string
  detail: string
  /// The files or folders it is about, on the server.
  paths: string[]
  discKey?: string
  canUpdateDetails: boolean
}

export type Cure = 'locate' | 'removeMissing' | 'shrink' | 'trash' | 'updateDetails' | 'create' | 'showImport'

/// What the page can do about a finding, the gentlest first.
export function cures(finding: Finding): Cure[] {
  switch (finding.kind) {
    case 'missingFiles': return ['locate', 'removeMissing']
    case 'largePictures': return ['shrink']
    case 'leftovers': return ['trash']
    case 'outOfDate': return finding.canUpdateDetails ? ['updateDetails', 'create'] : ['create']
    case 'halfRipped': return ['showImport']
    case 'missingDiscs':
    case 'duplicates': return []
  }
}
