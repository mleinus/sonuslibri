import type { ServiceStatus } from './types'

/// A service's standing as one line; for one that doesn't answer, when it last did.
export function said(service: ServiceStatus, now = new Date(), locale?: string): string {
  if (service.answering || !service.lastSeen) return service.words
  const seen = new Date(service.lastSeen)
  const today = seen.toDateString() === now.toDateString()
  const when = seen.toLocaleString(locale, { hour: '2-digit', minute: '2-digit', ...(today ? {} : { day: 'numeric', month: 'short' }) })
  return `${service.words} · last seen ${when}`
}
