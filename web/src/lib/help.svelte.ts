import { guide, split, topics } from './guide'
import { route } from './route.svelte'

export { topics }

/// Where a reader of the guide is: the section shown, the way back, a search, or the list
/// of pages.
export class Navigator {
  topic = $state('')
  back = $state<string[]>([])
  query = $state('')
  contents = $state(false)
  /// A heading inside the section to scroll to, when a link pointed at one.
  heading = $state<string | undefined>()

  constructor(topic: string) {
    this.topic = guide.section(topic)?.id ?? topic
    this.heading = split(topic).anchor
  }

  get canGoBack(): boolean {
    return this.contents || this.query.trim() !== '' || this.back.length > 0
  }

  go(id: string) {
    const to = guide.section(id)?.id ?? id
    if (to !== this.topic) this.back = [...this.back, this.topic]
    this.topic = to
    const anchor = split(id).anchor
    this.heading = anchor === split(to).anchor ? undefined : anchor
    this.query = ''
    this.contents = false
  }

  goBack() {
    if (this.contents) return void (this.contents = false)
    if (this.query.trim()) return void (this.query = '')
    const last = this.back.at(-1)
    if (last === undefined) return
    this.back = this.back.slice(0, -1)
    this.topic = last
    this.heading = undefined
  }
}

/// Help in the window's side panel, where the book's details are otherwise.
class Help {
  shown = $state(false)
  /// The Settings section shown, by its title, which is the guide's section for it.
  settingsTitle = $state<string | undefined>()
  readonly navigator = new Navigator(topics.library)

  /// The guide's section for what the page shows.
  get context(): string {
    const [view, id] = route.parts
    if (view === 'settings') return (this.settingsTitle && guide.titled('settings.md', this.settingsTitle)?.id) || 'settings.md'
    if (view === 'book' && id) return topics.book
    if (view === 'review' && id) return topics.review
    if (view === 'check') return topics.check
    if (view === 'queue') return topics.queue
    if (view === 'cd') return topics.cd
    return topics.library
  }

  open(topic = this.context) {
    if (!this.shown) this.navigator.back = []
    this.navigator.go(topic)
    this.shown = true
  }

  toggle() {
    if (this.shown) this.shown = false
    else this.open()
  }
}

export const help = new Help()
