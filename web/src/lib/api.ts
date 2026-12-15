/// What the server said no with, in its own words for the person.
export class ApiError extends Error {
  constructor(
    readonly status: number,
    message: string,
    /// Seconds to wait before trying again, when the server said so.
    readonly retryAfter?: number,
  ) {
    super(message)
  }
}

/// Called when the server no longer knows this page's session (it restarted, or the
/// password was changed elsewhere).
let signedOut: () => void = () => {}
export function onSignedOut(handler: () => void) {
  signedOut = handler
}

async function ask<T>(method: string, path: string, body?: unknown): Promise<T> {
  const raw = body instanceof Blob
  let answer: Response
  try {
    answer = await fetch(path, {
      method,
      headers: body === undefined || raw ? undefined : { 'Content-Type': 'application/json' },
      body: body === undefined ? undefined : raw ? body : JSON.stringify(body),
    })
  } catch {
    throw new ApiError(0, "The server can't be reached.")
  }
  const said = await answer.json().catch(() => ({}))
  if (answer.ok) return said as T
  if (answer.status === 401 && path !== '/api/session') signedOut()
  const wait = Number(answer.headers.get('Retry-After'))
  throw new ApiError(answer.status, typeof said.error === 'string' ? said.error : `The server answered ${answer.status}.`, wait > 0 ? wait : undefined)
}

export const api = {
  get: <T>(path: string) => ask<T>('GET', path),
  post: <T = { revision: number }>(path: string, body: unknown = {}) => ask<T>('POST', path, body),
  put: <T = { revision: number }>(path: string, body: unknown) => ask<T>('PUT', path, body),
  del: <T = { revision: number }>(path: string) => ask<T>('DELETE', path),
}

/// A query for the server's addresses ("name=01%20One.mp3&folder=…"). Not URLSearchParams:
/// that writes a space as "+", which the server keeps as a plus ("01+One.mp3").
export function query(fields: Record<string, string>): string {
  return Object.entries(fields).map(([key, value]) => `${encodeURIComponent(key)}=${encodeURIComponent(value)}`).join('&')
}

/// The words of whatever went wrong, for showing.
export function words(error: unknown): string {
  return error instanceof Error ? error.message : String(error)
}
