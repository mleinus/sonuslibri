<script lang="ts">
  // A book's chapters, unfolded under its card or its row in the library, as in the Mac app:
  // where the chapters stand and what to do about them, then every chapter (under its disc for
  // a CD set) with a button that listens from there. Chapters found and waiting for a look are
  // listed instead, with their times.
  import { api } from '../lib/api'
  import { attempt, can, perform } from '../lib/actions'
  import { app } from '../lib/app.svelte'
  import { doubtNote, doubtsOf, doubtText } from '../lib/discs'
  import { clock, counted } from '../lib/format'
  import { outline, type OutlineRow } from '../lib/outline'
  import { player } from '../lib/player.svelte'
  import type { Heading } from '../lib/review'
  import { route } from '../lib/route.svelte'
  import type { BookSummary } from '../lib/types'
  import Icon from './Icon.svelte'

  let { book, id, close }: { book: BookSummary; id: string; close: () => void } = $props()

  const marks = { done: 'done', attention: 'alert', part: 'half', todo: 'circle', waiting: 'circle', busy: 'wave', review: 'wave' }
  const lights = { good: ['good', 'done', 'Checks passed'], minor: ['warn', 'alert', 'Minor problems'], severe: ['bad', 'alert', 'Serious problems'] } as const

  const view = $derived(app.books.get(book.id))
  const rows = $derived(view ? outline(view.book) : [])
  const line = $derived(book.checklist.find((one) => one.text === book.chapterText))
  const next = $derived(line?.action && line.action.id !== 'editChapters' && line.action.id !== 'reviewChapters' ? line.action : undefined)
  /// Up to three columns, filled down first, so a long book doesn't make a long panel.
  const columns = $derived(Math.max(1, Math.min(3, Math.floor(rows.length / 6) + 1)))
  let found = $state<Heading[] | null>(null)

  $effect(() => {
    app.want(book.id)
  })

  // The chapters found are read again when listening changes what is waiting.
  $effect(() => {
    if (!book.review) return void (found = null)
    void JSON.stringify(app.state?.finding)
    api.get<{ headings: Heading[] }>(`/api/books/${book.id}/headings`).then(
      (heard) => (found = heard.headings.filter((heading) => !heading.skipped)),
      () => (found = []),
    )
  })

  const sounding = $derived(player.bookID === book.id ? rows.find((row) => row.chapter.id === player.chapter?.chapter.id) : undefined)
  const discOf = (row: OutlineRow) => row.chapter.files[0]?.disc
  const tracks = (disc: number) => rows.filter((row) => discOf(row) === disc).length
  /// Whether the sound is in this chapter, or in this disc when one is named.
  const holds = (row: OutlineRow, disc?: number) => !!sounding && (disc === undefined ? sounding === row : discOf(sounding) === disc)
  const playing = (row: OutlineRow, disc?: number) => player.playing && holds(row, disc)

  /// Listening from a chapter (or a disc) on; its own button pauses it and goes on again.
  function listen(row: OutlineRow, disc?: number) {
    if (holds(row, disc)) player.toggle()
    else player.play(book.id, row.start)
  }
</script>

<section {id} class="chapters" aria-label="Chapters of {book.title || 'Untitled'}">
  <header>
    <hgroup>
      <h3>{book.title || 'Untitled'}</h3>
      <p class="small muted">
        {#if line}<span class="mark" data-state={line.state}><Icon name={marks[line.state]} /></span>{/if}
        {book.review ? 'Ready to review' : book.chapterText}
      </p>
    </hgroup>
    {#if book.review}
      <button class="btn" title="Put the chapters found away and leave the book as it is. Find Chapters brings them back."
        onclick={() => attempt(() => api.post(`/api/books/${book.id}/review/dont-use`))}>Don't Use</button>
      <button class="btn primary" onclick={() => route.go(`review/${book.id}`)}>Review…</button>
    {:else}
      {#if can(next)}<button class="btn" onclick={() => perform(next, book)}>{next.title}</button>{/if}
      <button class="btn" onclick={() => route.go(`book/${book.id}`)}>Edit Chapters</button>
    {/if}
    <button class="btn icon" aria-label="Hide chapters" title="Hide the chapters" onclick={close}><Icon name="close" /></button>
  </header>

  {#if !view}
    <p class="small muted">Reading the chapters…</p>
  {:else if !rows.length}
    <p class="small muted">No audio yet</p>
  {:else if book.review}
    {#if found}
      <p class="small muted">{counted(found.length, 'chapter')} found by analysing the book. The book is still {counted(book.chapters, 'file')} until they are used.</p>
      <ol class="lines" style:--count={Math.max(1, Math.min(3, Math.floor(found.length / 6) + 1))}>
        {#each found as heading (heading.id)}
          <li><span class="time">{clock(heading.start)}</span><span class="name">{heading.name || heading.title}</span></li>
        {/each}
      </ol>
    {/if}
  {:else}
    <ol class="lines" style:--count={columns}>
      {#each rows as row, index (row.chapter.id)}
        {#if row.disc !== undefined}
          {@const disc = row.disc}
          {@const check = view.book.discChecks?.[disc]}
          <li class="disc">
            <button class="btn icon plain" aria-label={playing(row, disc) ? `Pause disc ${disc}` : `Play disc ${disc}`} title={playing(row, disc) ? 'Pause' : 'Listen to this disc from its first track'}
              aria-pressed={playing(row, disc)} onclick={() => listen(row, disc)}><Icon name={playing(row, disc) ? 'pause' : 'play'} /></button>
            {#if check}<span class="state {lights[check.level][0]}" role="img" aria-label={lights[check.level][2]}><Icon name={lights[check.level][1]} /></span>{/if}
            <b>Disc {disc}</b>
            <span class="name muted" title={check?.tracks?.map((one) => `Track ${one.track}: ${doubtText(one)}`).join('\n') ?? check?.notes.join('\n')}>{check?.tracks?.length ? doubtNote(check) : `${counted(tracks(disc), 'track')}${doubtNote(check) ? ` · ${doubtNote(check)}` : ''}`}</span>
            <span class="time">{clock(view.book.discLengths?.[disc] ?? 0)}</span>
          </li>
        {/if}
        {@const doubts = doubtsOf(view.book, row.chapter)}
        <li class:on={sounding === row} class:inset={discOf(row) !== undefined}>
          <button class="btn icon plain" aria-label={playing(row) ? 'Pause' : `Listen from ${row.chapter.name}`} title={playing(row) ? 'Pause' : 'Listen from here'}
            aria-pressed={playing(row)} onclick={() => listen(row)}><Icon name={playing(row) ? 'pause' : 'play'} /></button>
          <span class="number">{index + 1}</span>
          {#if doubts.length}
            {@const said = doubts.map((one) => (doubts.length > 1 ? `Track ${one.track}: ` : '') + doubtText(one)).join('\n')}
            <span class="name doubted"><span class="text">{row.chapter.name}</span><span class="state {doubts.some((one) => one.severe) ? 'bad' : 'warn'}" role="img" aria-label={said} title={said}><Icon name="alert" /></span></span>
          {:else}
            <span class="name">{row.chapter.name}</span>
          {/if}
          <span class="time">{clock(row.seconds)}</span>
        </li>
      {/each}
    </ol>
  {/if}
</section>
