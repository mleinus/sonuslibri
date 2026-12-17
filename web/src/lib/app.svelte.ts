import { SvelteMap } from 'svelte/reactivity'
import { api, onSignedOut } from './api'
import { chime } from './chime'
import { afterError, apply, refresh } from './events'
import type { About, BookView, StateView } from './types'

const events = ['hello', 'library', 'activity', 'rips', 'plugins', 'queue', 'status', 'alert', 'undo', 'questions', 'discs', 'finding', 'services', 'update', 'book', 'sound', 'notice']

/// The one copy of what the server knows, kept current by its events. Every view reads it;
/// nothing else holds server state.
class App {
  about = $state<About | null>(null)
  state = $state<StateView | null>(null)
  books = new SvelteMap<string, BookView>()
  /// False while the stream of events is down; the page then shows what it last knew.
  connected = $state(false)
  /// Why the server couldn't be asked at all, when it couldn't.
  problem = $state('')

  private stream: EventSource | null = null
  private again: ReturnType<typeof setTimeout> | undefined

  constructor() {
    onSignedOut(() => {
      this.disconnect()
      if (!this.about) return
      this.about.signedIn = false
      // Without a password the page only opens its session again: the server forgot it on restarting.
      if (this.about.access === 'open') void this.reopen()
    })
  }

  private reopening: Promise<void> | null = null
  private reopen(): Promise<void> {
    this.reopening ??= this.start().finally(() => (this.reopening = null))
    return this.reopening
  }

  /// Where the page stands: what to show before the library can be.
  get stage(): 'starting' | 'signIn' | 'setup' | 'library' {
    const about = this.about
    if (!about) return 'starting'
    if (about.access === 'password' && !about.signedIn) return 'signIn'
    if (about.access === 'undecided' || !about.setupDone) return 'setup'
    return 'library'
  }

  async start() {
    try {
      const about = await api.get<About>('/api/about')
      // Without a password the page gets in by being opened; another program needs the token.
      if (about.access === 'open' && !about.signedIn) {
        await api.post('/api/session')
        about.signedIn = true
      }
      this.about = about
      this.problem = ''
    } catch (error) {
      this.problem = error instanceof Error ? error.message : String(error)
      return
    }
    if (this.stage === 'library') this.connect()
  }

  /// Reads again how the page is protected, after that was changed.
  async refresh() {
    this.about = await api.get<About>('/api/about')
  }

  async signOut() {
    await api.del('/api/session')
    this.disconnect()
    await this.start()
  }

  /// Asks for a book in full when the page hasn't been told of it yet; its events keep it current.
  async want(id: string) {
    if (this.books.has(id)) return
    try {
      const view = await api.get<BookView>(`/api/books/${id}`)
      if (!this.books.has(id)) this.books.set(id, view)
    } catch {
      // A book removed meanwhile: the list no longer has it either.
    }
  }

  private connect() {
    if (this.stream) return
    const stream = new EventSource('/api/events')
    this.stream = stream
    stream.onopen = () => (this.connected = true)
    // The browser tries again by itself; a session the server forgot shows as 401 on the
    // next thing asked, which is asked here so that it shows at once.
    stream.onerror = () => {
      this.connected = false
      const then = (stage: App['stage'] | null) => {
        if (this.stream !== stream) return
        const what = afterError(stream.readyState === EventSource.CLOSED, stage)
        if (what === 'wait') return
        this.stream = null
        stream.close()
        if (what === 'leave') return this.disconnect()
        this.again = setTimeout(() => this.connect(), 3000)
      }
      api.get<About>('/api/about').then((about) => {
        this.about = about
        if (about.access === 'open' && !about.signedIn && this.stream === stream) {
          this.stream = null
          stream.close()
          return void this.reopen()
        }
        then(this.stage)
      }, () => then(null))
    }
    for (const name of events) {
      stream.addEventListener(name, (event) => {
        const data = JSON.parse((event as MessageEvent<string>).data)
        if (name === 'sound' || name === 'notice') return void this.tell(name, data)
        const known = { state: this.state, books: this.books }
        if (apply(known, name, data) && known.state !== this.state) this.state = known.state
        if (name === 'hello') void refresh(known, (id) => api.get<BookView>(`/api/books/${id}`))
      })
    }
  }

  private disconnect() {
    clearTimeout(this.again)
    this.stream?.close()
    this.stream = null
    this.connected = false
    this.state = null
    this.books.clear()
  }

  /// A sound or a notice the engine wants the person to have.
  private tell(name: string, data: { name?: string; title?: string; body?: string }) {
    if (name === 'sound') return chime(data.name ?? '')
    if (name === 'notice' && data.title && 'Notification' in window && Notification.permission === 'granted' && document.hidden) {
      new Notification(data.title, { body: data.body })
    }
  }
}

export const app = new App()
