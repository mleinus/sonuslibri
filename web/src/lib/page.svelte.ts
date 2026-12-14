import { SvelteSet } from 'svelte/reactivity'
import { app } from './app.svelte'
import { extend, grouped, shown, type Filter, type Grouping } from './books'
import type { BookSummary } from './types'

/// A choice this browser keeps between visits.
function kept<T extends string>(name: string, among: readonly T[], otherwise: T): T {
  const was = localStorage.getItem(`sonuslibri.${name}`) as T | null
  return was && among.includes(was) ? was : otherwise
}

/// What this page shows of the library: which list, how, and what is selected. The page's
/// own; the server knows none of it.
class Page {
  filter = $state<Filter>('all')
  grouping = $state(kept<Grouping>('grouping', ['authors', 'series', 'readers'], 'authors'))
  layout = $state(kept<'cards' | 'list'>('layout', ['cards', 'list'], 'cards'))
  search = $state('')
  selected = new SvelteSet<string>()
  /// Where a shift-click runs from, and what the arrow keys move.
  anchor = $state<string | null>(null)
  /// The side panels: as the window's width has them until their toolbar button says otherwise.
  side = $state<'on' | 'off' | undefined>(undefined)
  inspect = $state<'on' | 'off' | undefined>(undefined)
  /// A line said at the bottom of the window, with Undo when what it tells of can be taken back.
  toast = $state<{ words: string; undo: boolean } | null>(null)
  /// Something to agree to before it is done: what, and the button that does it.
  /// The book whose details are being looked for in the catalogues; with `chaptersOnly`,
  /// only its chapters (Fetch Chapters, from Edit Chapters).
  lookingUp = $state<BookSummary | null>(null)
  chaptersOnly = $state(false)
  asking = $state<{ title: string; message: string; button: string; danger?: boolean; run: () => unknown } | null>(null)

  private clearing: ReturnType<typeof setTimeout> | undefined

  books = $derived(app.state?.library.books ?? [])
  groups = $derived(grouped(shown(this.books, this.filter, this.search), this.grouping))
  /// The shown books in the order they are shown.
  order = $derived(this.groups.flatMap((group) => group.books.map((book) => book.id)))
  /// The selected books that are still in the library.
  picked = $derived(this.books.filter((book) => this.selected.has(book.id)))
  /// The one selected book, when it is one: what the book panel is about.
  one = $derived<BookSummary | undefined>(this.picked.length === 1 ? this.picked[0] : undefined)

  /// Fetch Metadata for the book, or with `chaptersOnly` Fetch Chapters.
  lookUp(book: BookSummary, chaptersOnly = false) {
    this.chaptersOnly = chaptersOnly
    this.lookingUp = book
  }

  keep() {
    localStorage.setItem('sonuslibri.grouping', this.grouping)
    localStorage.setItem('sonuslibri.layout', this.layout)
  }

  /// A click on a book: alone it selects that one, with ⌘ or Ctrl it adds or takes away,
  /// with Shift it selects the run from the last one clicked.
  pick(id: string, event?: { metaKey: boolean; ctrlKey: boolean; shiftKey: boolean }) {
    if (event?.shiftKey && this.anchor) {
      this.only(extend(this.order, this.anchor, id))
      return
    }
    if (event?.metaKey || event?.ctrlKey) {
      if (!this.selected.delete(id)) this.selected.add(id)
    } else {
      this.only([id])
    }
    this.anchor = id
  }

  only(ids: string[]) {
    this.selected.clear()
    for (const id of ids) this.selected.add(id)
  }

  /// The arrow keys: the book before or after the last one picked.
  step(by: number) {
    const at = this.anchor ? this.order.indexOf(this.anchor) : -1
    const next = this.order[Math.min(Math.max(at + by, 0), this.order.length - 1)]
    if (next) this.pick(next)
    return next
  }

  say(words: string, undo = false) {
    clearTimeout(this.clearing)
    this.toast = { words, undo }
    this.clearing = setTimeout(() => (this.toast = null), undo ? 12000 : 7000)
  }
}

export const page = new Page()
