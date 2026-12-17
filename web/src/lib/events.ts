import type { BookView, StateView } from './types'

/// What the page knows of the server: the state, and the books it was told of in full.
export interface Known {
  state: StateView | null
  books: Map<string, BookView>
}

/// The slices of the state that come as events of their own, each whole.
const slices = ['library', 'activity', 'rips', 'plugins', 'queue', 'status', 'alert', 'questions', 'discs', 'finding', 'services', 'update'] as const

/// Takes one event from `/api/events` into what the page knows. Returns false for an event
/// that changes nothing here (a sound, a notice, one older than what is known).
export function apply(known: Known, name: string, data: Record<string, unknown>): boolean {
  if (name === 'hello') {
    known.state = data as unknown as StateView
    forget(known)
    return true
  }
  const state = known.state
  const revision = data.revision
  if (!state || typeof revision !== 'number' || revision < state.revision) return false

  if (name === 'book') {
    const { revision: _, id, ...view } = data
    known.books.set(id as string, view as unknown as BookView)
  } else if (name === 'undo') {
    Object.assign(state, data.undo)
  } else if ((slices as readonly string[]).includes(name)) {
    Object.assign(state, { [name]: data[name] })
    if (name === 'library') forget(known)
  } else {
    return false
  }
  state.revision = revision
  return true
}

/// A book that left the library is told only by the list no longer having it.
function forget(known: Known) {
  const there = new Set(known.state?.library.books.map((book) => book.id))
  for (const id of known.books.keys()) if (!there.has(id)) known.books.delete(id)
}

/// After a new `hello` the books known in full may have changed while the page heard
/// nothing (the computer slept, the server restarted): each is asked for again. The old one
/// stays in view until its answer comes; one that can't be had any more is let go.
export async function refresh(known: Known, ask: (id: string) => Promise<BookView>) {
  for (const id of [...known.books.keys()]) {
    try {
      const view = await ask(id)
      if (known.books.has(id)) known.books.set(id, view)
    } catch {
      known.books.delete(id)
    }
  }
}

/// What to do when the stream of events fails. A browser tries again by itself after a lost
/// connection, but gives up for good when it is answered with an error (a proxy in front
/// of a server that is restarting): then the page opens the stream again itself.
/// `stage` is null when the server couldn't be asked where the page stands.
export function afterError(closed: boolean, stage: 'starting' | 'signIn' | 'setup' | 'library' | null): 'wait' | 'reopen' | 'leave' {
  if (stage === 'signIn' || stage === 'setup') return 'leave'
  return closed ? 'reopen' : 'wait'
}
