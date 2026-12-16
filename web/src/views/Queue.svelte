<script lang="ts">
  // What the server is doing and what waits its turn: the job running, discs being
  // imported, books to be made, books being listened to, and books waiting for a look.
  import { api } from '../lib/api'
  import { attempt, create } from '../lib/actions'
  import { app } from '../lib/app.svelte'
  import { clock, counted } from '../lib/format'
  import { underWay } from '../lib/making'
  import { page } from '../lib/page.svelte'
  import { hearingOf } from '../lib/review'
  import { route } from '../lib/route.svelte'
  import type { BookSummary } from '../lib/types'
  import Cover from '../ui/Cover.svelte'
  import Icon from '../ui/Icon.svelte'
  import Segments from '../ui/Segments.svelte'

  const server = $derived(app.state)
  const books = $derived(new Map((server?.library.books ?? []).map((book) => [book.id, book])))
  const known = (ids: string[]) => ids.map((id) => books.get(id)).filter((book): book is BookSummary => !!book)
  const activity = $derived(server?.activity ?? null)
  const waiting = $derived(known(server?.queue.waiting ?? []))
  const hearing = $derived(known((server?.finding?.hearing ?? []).map((one) => one.book)))
  const review = $derived(known(server?.finding?.review ?? []))
  const unmade = $derived((server?.library.books ?? []).filter((book) => book.created === 'notCreated' && book.chapters > 0 && !book.queued && !book.creating))
  const nothing = $derived(underWay(server) === 0 && !review.length)
  let run = $state<'run' | 'pause'>('run')
  $effect(() => {
    run = server?.queue.paused ? 'pause' : 'run'
  })

  const post = (path: string, body: Record<string, unknown> = {}) => attempt(() => api.post(path, body))
  const clear = () => (page.asking = { title: 'Clear the queue?', message: 'Everything waiting its turn is taken out. What runs now goes on.', button: 'Clear', danger: true, run: () => post('/api/queue/clear') })
</script>

{#snippet job(book: BookSummary, words: string)}
  <li class="panel">
    <Cover id={book.id} title={book.title} picture={book.cover} size={80} />
    <div><b>{book.title || 'Untitled'}{book.author ? ` — ${book.author}` : ''}</b><p class="small muted">{words}</p></div>
  </li>
{/snippet}

<main class="main task" aria-label="Queue">
  <div class="sub">
    <button class="btn icon plain" aria-label="Back to the library" title="Back to the library" onclick={() => route.go('')}><Icon name="back" /></button>
    <hgroup class="grow"><h1>Queue</h1><p class="small muted">Done one after another</p></hgroup>
    <Segments label="Queue" choices={['run', 'pause'] as const} bind:value={run} onchange={() => post('/api/queue/pause', { paused: run === 'pause' })}>
      {#snippet option(choice)}<Icon name={choice === 'run' ? 'play' : 'pause'} />{choice === 'run' ? 'Run' : 'Pause'}{/snippet}
    </Segments>
    <button class="btn" disabled={!unmade.length} title="Queue every book that has audio and no audiobook yet" onclick={() => create(unmade)}>Create All Not Yet Created</button>
    <button class="btn" disabled={!waiting.length && !server?.queue.adds} onclick={clear}>Clear…</button>
  </div>
  <div class="body">
    {#if nothing}
      <div class="empty"><h2>Nothing is waiting</h2><p>Books being made, discs being imported and books being listened to show up here.</p></div>
    {/if}

    {#if activity || server?.rips.length}
      <h3>Now</h3>
      <ul class="jobs">
        {#if activity}
          <li class="panel">
            <div><b>{activity.title}</b><progress value={activity.fraction} aria-label="How far it is"></progress><p class="small muted">{activity.step}{activity.timeLeft ? ` · ${activity.timeLeft}` : ''}</p></div>
            <button class="btn danger" disabled={activity.canceled} onclick={() => post('/api/activity/stop')}>{activity.canceled ? 'Stopping…' : 'Stop'}</button>
          </li>
        {/if}
        {#each server?.rips ?? [] as rip (rip.discKey ?? rip.title)}
          <li class="panel">
            <div><b>{rip.title}</b><progress value={rip.fraction} aria-label="How far the disc is"></progress><p class="small muted">{rip.step}{rip.timeLeft ? ` · ${rip.timeLeft}` : ''}</p></div>
            <button class="btn" onclick={() => route.go('cd')}>Show</button>
          </li>
        {/each}
      </ul>
    {/if}

    {#if server?.queue.adds}
      <h3>Waiting to Be Added</h3>
      <ul class="jobs">
        {#each { length: server.queue.adds } as _, index (index)}
          <li class="panel">
            <div><b>{counted(1, 'batch')} of files</b><p class="small muted">Added when what runs now is done</p></div>
            <button class="btn icon plain" aria-label="Take out of the queue" title="Take out of the queue" onclick={() => post('/api/queue/remove', { index })}><Icon name="close" /></button>
          </li>
        {/each}
      </ul>
    {/if}

    {#if waiting.length}
      <h3>Waiting to Be Created{server?.queue.paused ? ' · paused' : ''}</h3>
      <ul class="jobs">{#each waiting as book (book.id)}{@render job(book, 'Waiting its turn')}{/each}</ul>
    {/if}

    {#if hearing.length}
      <h3>Finding Chapters</h3>
      <ul class="jobs">
        {#each hearing as book (book.id)}
          <li class="panel">
            <Cover id={book.id} title={book.title} picture={book.cover} size={80} />
            <div><b>{book.title || 'Untitled'}</b><p class="small muted">{hearingOf(server?.finding, book.id)}</p></div>
            <button class="btn" onclick={() => post('/api/listen/stop', { books: [book.id] })}>Stop</button>
            {#if server?.finding?.hearing.find((one) => one.now)?.book === book.id}
              {#if server.finding.found.length}
                <ol class="heard small" aria-label="Chapters heard so far">
                  {#each server.finding.found as chapter, index (index)}
                    <li><time>{clock(chapter.start)}</time><span class="name">{chapter.title}</span><span class="muted words">“{chapter.heard}”</span></li>
                  {/each}
                </ol>
              {:else}
                <p class="heard small muted">No chapter headings heard yet. They show here as they are heard.</p>
              {/if}
            {/if}
          </li>
        {/each}
      </ul>
    {/if}

    {#if review.length}
      <h3>Ready to Review</h3>
      <ul class="jobs">
        {#each review as book (book.id)}
          <li class="panel">
            <Cover id={book.id} title={book.title} picture={book.cover} size={80} />
            <div><b>{book.title || 'Untitled'}</b><p class="small muted">{counted(book.chapters, 'chapter')} now</p></div>
            <button class="btn primary" onclick={() => route.go(`review/${book.id}`)}>Review…</button>
          </li>
        {/each}
      </ul>
    {/if}
  </div>
</main>
