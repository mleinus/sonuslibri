/// "2:45:30", "4:51", "0:07": a length as the Mac app writes it.
export function clock(seconds: number): string {
  const whole = Math.max(0, Math.round(seconds))
  const h = Math.floor(whole / 3600)
  const m = Math.floor((whole % 3600) / 60)
  const s = String(whole % 60).padStart(2, '0')
  return h > 0 ? `${h}:${String(m).padStart(2, '0')}:${s}` : `${m}:${s}`
}

/// "1 chapter", "24 chapters".
export function counted(count: number, word: string): string {
  return `${count} ${word}${count === 1 ? '' : 's'}`
}

/// "5 hours, 12 minutes, 3 seconds": a length in words, as the Mac app writes it.
export function longDuration(seconds: number): string {
  const total = Math.max(0, Math.round(seconds))
  const h = Math.floor(total / 3600), m = Math.floor((total % 3600) / 60), s = total % 60
  const parts = [h > 0 ? counted(h, 'hour') : '', m > 0 ? counted(m, 'minute') : ''].filter(Boolean)
  if (s > 0 || !parts.length) parts.push(counted(s, 'second'))
  return parts.join(', ')
}

/// "280 MB", "1.5 GB": a size to the precision an estimate has.
export function size(bytes: number): string {
  const megabytes = bytes / 1_000_000
  return megabytes >= 1000 ? `${(megabytes / 1000).toFixed(1)} GB` : `${Math.max(1, Math.round(megabytes))} MB`
}
