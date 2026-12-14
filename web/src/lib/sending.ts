/// What the server takes from a browser (`GET /api/uploads`).
export interface Sendable {
  kinds: string[]
  largest: number
}

export interface Picked {
  file: File
  /// Where it lay in what was dropped or chosen ("Book/CD 1/01.mp3"); empty for a lone file.
  path: string
}

/// The folders a file was in and its name, from its path in what was picked.
export function placed(path: string): { folder: string; name: string } {
  const parts = path.split('/').filter(Boolean)
  return { folder: parts.slice(0, -1).join('/'), name: parts.at(-1) ?? '' }
}

/// The picked files the server will take, and how many it won't: other kinds of file
/// (pictures and notes lie in most audiobook folders) and ones over its limit.
export function sendable(picked: Picked[], can: Sendable) {
  const left = { other: 0, large: 0 }
  const send = picked.flatMap(({ file, path }) => {
    const kind = file.name.includes('.') ? file.name.split('.').at(-1)!.toLowerCase() : ''
    if (file.name.startsWith('.') || !can.kinds.includes(kind)) left.other += 1
    else if (file.size > can.largest) left.large += 1
    else return [{ file, name: file.name, folder: placed(path || file.name).folder }]
    return []
  })
  return { send, left }
}

/// An id for a batch of uploads. Made from random bytes: `crypto.randomUUID` exists only on
/// secure pages, and a home server is mostly reached over plain http.
export function batchId(): string {
  const bytes = crypto.getRandomValues(new Uint8Array(16))
  bytes[6] = (bytes[6]! & 0x0f) | 0x40
  bytes[8] = (bytes[8]! & 0x3f) | 0x80
  const hex = [...bytes].map((byte) => byte.toString(16).padStart(2, '0')).join('')
  return `${hex.slice(0, 8)}-${hex.slice(8, 12)}-${hex.slice(12, 16)}-${hex.slice(16, 20)}-${hex.slice(20)}`
}
