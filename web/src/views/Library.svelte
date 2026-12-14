<script lang="ts">
  import { api } from '../lib/api'
  import { attempt, remove } from '../lib/actions'
  import { app } from '../lib/app.svelte'
  import { groupings, steps } from '../lib/books'
  import { clock, counted } from '../lib/format'
  import { page } from '../lib/page.svelte'
  import { route } from '../lib/route.svelte'
  import type { BookSummary } from '../lib/types'
  import ChaptersPanel from '../ui/ChaptersPanel.svelte'
  import Cover from '../ui/Cover.svelte'
  import Icon from '../ui/Icon.svelte'
  import Segments from '../ui/Segments.svelte'

  const words = { done: 'done', part: 'partly done', next: 'the next step', todo: 'not done yet' }
  const series = (book: BookSummary) => (book.series ? `${book.series}${book.seriesNumber ? `, Book ${book.seriesNumber}` : ''}` : '')
  const standing = (book: BookSummary) => (book.creating ? 'Being made' : book.queued ? 'In the queue' : (book.nextStep?.title.replace('…', '') ?? 'Done'))
  let { add }: { add: () => void } = $props()
  let main: HTMLElement
  /// The book whose chapters show under its row, and how many cards make a row.
  let unfolded = $state<string | null>(null)
  let columns = $state(1)

  function measure(grid: HTMLElement) {
    const watch = new ResizeObserver(() => (columns = Math.max(1, getComputedStyle(grid).gridTemplateColumns.split(' ').length)))
    watch.observe(grid)
    return () => watch.disconnect()
  }

  /// Where the open panel goes in a group: after the last card of the row its book is in.
  function panelAfter(books: BookSummary[]): { book: BookSummary; after: number; column: number } | null {
    const at = books.findIndex((book) => book.id === unfolded)
    if (at < 0) return null
    return { book: books[at]!, after: Math.min(books.length - 1, (Math.floor(at / columns) + 1) * columns - 1), column: at % columns }
  }

  const unfold = (id: string) => {
    page.only([id])
    page.anchor = id
    unfolded = unfolded === id ? null : id
  }

  function keys(event: KeyboardEvent) {
    if ((event.target as HTMLElement).closest('input, textarea, select, dialog')) return
    const move = { ArrowRight: 1, ArrowDown: 1, ArrowLeft: -1, ArrowUp: -1 }[event.key]
    if (move) {
      event.preventDefault()
      const id = page.step(move)
      if (id && unfolded) unfolded = id
      if (id) main.querySelector<HTMLElement>(`[data-book="${id}"]`)?.focus()
    } else if ((event.key === 'Delete' || event.key === 'Backspace') && page.picked.length) {
      event.preventDefault()
      remove(page.picked)
    } else if (event.key === 'a' && (event.metaKey || event.ctrlKey) && page.order.length) {
      event.preventDefault()
      page.only(page.order)
    } else if (event.key === 'Escape') {
      unfolded = null
      page.only([])
    }
  }

  const open = (id: string) => route.go(`book/${id}`)

  async function newBook() {
    const made = await attempt(() => api.post<{ book: string }>('/api/books'))
    if (made) page.only([made.book])
  }

  const chosen = (id: string) => (event: MouseEvent | KeyboardEvent) => {
    if (event instanceof KeyboardEvent && event.key !== 'Enter' && event.key !== ' ') return
    if (event instanceof KeyboardEvent) event.preventDefault()
    // Enter opens the book's chapters, as a double click does; Space shows or hides them
    // under the book. A click selects, and moves open chapters to the book clicked.
    if (event instanceof KeyboardEvent) return event.key === 'Enter' ? open(id) : unfold(id)
    page.pick(id, event)
    if (unfolded) unfolded = event.metaKey || event.ctrlKey || event.shiftKey ? null : id
  }
</script>

<svelte:window onkeydown={keys} />

<!-- A click on the empty space between the books deselects them, as in the Mac app. -->
<!-- svelte-ignore a11y_click_events_have_key_events, a11y_no_noninteractive_element_interactions -->
<main class="main" bind:this={main} onclick={(event) => { if (!(event.target as HTMLElement).closest('[data-book], .sub, .chapters')) { unfolded = null; page.only([]) } }}>
  {#if !app.state}
    <div class="empty"><p>{app.connected ? '' : 'Connecting to the server…'}</p></div>
  {:else if !page.books.length}
    <div class="empty">
      <h1>Start with a book</h1>
      <p>Add audio files or a folder of them. You can also drop files anywhere on this page.</p>
      <p><button class="btn primary large" onclick={add}><Icon name="file" />Add Files</button></p>
    </div>
  {:else}
    <div class="sub">
      <span class="grow"></span>
      <Segments label="Group by" choices={['authors', 'series', 'readers'] as const} bind:value={page.grouping} onchange={() => page.keep()}>
        {#snippet option(choice)}{groupings[choice].title}{/snippet}
      </Segments>
      <span class="grow"></span>
      <button class="btn" title="An empty book, to add files or a CD to" onclick={newBook}><Icon name="plus" />New Book</button>
      <Segments label="Show as" choices={['cards', 'list'] as const} bind:value={page.layout} onchange={() => page.keep()}>
        {#snippet option(choice)}<span role="img" aria-label={choice === 'cards' ? 'Covers' : 'List'}><Icon name={choice === 'cards' ? 'grid' : 'list'} /></span>{/snippet}
      </Segments>
    </div>
    <div class="body">
      {#if !page.groups.length}
        <div class="empty"><p>{page.search.trim() ? `No book here matches “${page.search.trim()}”.` : 'No books in this list.'}</p></div>
      {:else if page.layout === 'cards'}
        {#each page.groups as group (group.name)}
          {@const panel = panelAfter(group.books)}
          <h2>{group.name}</h2>
          <div class="cards" {@attach measure}>
            {#each group.books as book, index (book.id)}
              <div class="panel card" role="option" tabindex="0" data-book={book.id} aria-selected={page.selected.has(book.id)} onclick={chosen(book.id)} ondblclick={() => open(book.id)} onkeydown={chosen(book.id)}>
                <Cover id={book.id} title={book.title} picture={book.cover} />
                <button class="btn icon remove" aria-label="Remove {book.title || 'Untitled'}" title="Remove from the library" onclick={(event) => { event.stopPropagation(); remove([book]) }}><Icon name="close" /></button>
                <b>{book.title || 'Untitled'}</b>
                <span>{book.author || 'No Author'}</span>
                <span class="series">{series(book)}</span>
                {#if book.chapters}
                  <button class="unfolds small" aria-expanded={unfolded === book.id} aria-controls={unfolded === book.id ? 'chapters' : undefined}
                    title={unfolded === book.id ? 'Hide the chapters (Space)' : 'Show the chapters (Space)'} onclick={(event) => { event.stopPropagation(); unfold(book.id) }}>
                    {counted(book.chapters, 'chapter')} · {clock(book.seconds)}<Icon name="down" />
                  </button>
                {:else}
                  <span class="small muted">{clock(book.seconds)}</span>
                {/if}
                <div class="steps">
                  {#each steps(book) as mark (mark.name)}
                    <span class="step" data-state={mark.state} role="img" title="{mark.name}: {words[mark.state]}" aria-label="{mark.name}: {words[mark.state]}"><Icon name={mark.glyph} /></span>
                  {/each}
                </div>
              </div>
              {#if panel?.after === index}
                <div class="unfolded" style:--column={panel.column} style:--columns={columns}>
                  <ChaptersPanel id="chapters" book={panel.book} close={() => (unfolded = null)} />
                </div>
              {/if}
            {/each}
          </div>
        {/each}
      {:else}
        <table class="list panel">
          <thead><tr><th class="art"></th><th>Title</th><th>Author</th><th>Read by</th><th class="num">Chapters</th><th class="num">Length</th><th>Next</th><th class="num"></th></tr></thead>
          {#each page.groups as group (group.name)}
            <tbody>
              <tr class="group"><th colspan="8" scope="rowgroup">{group.name}</th></tr>
              {#each group.books as book (book.id)}
                <tr tabindex="0" data-book={book.id} aria-selected={page.selected.has(book.id)} onclick={chosen(book.id)} ondblclick={() => open(book.id)} onkeydown={chosen(book.id)}>
                  <td class="art"><Cover id={book.id} title={book.title} picture={book.cover} size={80} /></td>
                  <td><b>{book.title || 'Untitled'}</b></td>
                  <td>{book.author || 'No Author'}</td>
                  <td>{book.narrator}</td>
                  <td class="num">
                    {#if book.chapters}
                      <button class="unfolds" aria-expanded={unfolded === book.id} aria-controls={unfolded === book.id ? 'chapters' : undefined}
                        aria-label="{counted(book.chapters, 'chapter')}: {unfolded === book.id ? 'hide' : 'show'} them" title={unfolded === book.id ? 'Hide the chapters (Space)' : 'Show the chapters (Space)'}
                        onclick={(event) => { event.stopPropagation(); unfold(book.id) }}>{book.chapters}<Icon name="down" /></button>
                    {:else}0{/if}
                  </td>
                  <td class="num">{clock(book.seconds)}</td>
                  <td class="muted">{standing(book)}</td>
                  <td class="num"><button class="btn icon plain" aria-label="Remove {book.title || 'Untitled'}" title="Remove from the library" onclick={(event) => { event.stopPropagation(); remove([book]) }}><Icon name="close" /></button></td>
                </tr>
                {#if unfolded === book.id}
                  <tr class="unfolded"><td colspan="8"><ChaptersPanel id="chapters" {book} close={() => (unfolded = null)} /></td></tr>
                {/if}
              {/each}
            </tbody>
          {/each}
        </table>
      {/if}
    </div>
  {/if}
</main>
