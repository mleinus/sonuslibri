<script lang="ts">
  // Looking at what was found for a book before it is used: the catalogue's match, the
  // chapter beginnings heard in the audio, and the catalogue's own chapter list.
  import { api } from '../lib/api'
  import { attempt } from '../lib/actions'
  import { app } from '../lib/app.svelte'
  import { clock, counted } from '../lib/format'
  import { page } from '../lib/page.svelte'
  import { player } from '../lib/player.svelte'
  import { namesAfter, skippedAfter, type CompareView, type Heading, type ReviewView } from '../lib/review'
  import { route } from '../lib/route.svelte'
  import Icon from '../ui/Icon.svelte'

  let { id }: { id: string } = $props()

  let review = $state<ReviewView | null>(null)
  let heard = $state<{ headings: Heading[]; spokenTitles: boolean; hasSpokenTitles: boolean } | null>(null)
  let compared = $state<CompareView | null>(null)
  let missing = $state(false)
  let search = $state({ title: '', author: '' })
  let searched = $state('')
  let asked = false

  async function read() {
    try {
      review = await api.get<ReviewView>(`/api/books/${id}/review`)
      missing = false
    } catch {
      missing = true
      return
    }
    if (!asked) {
      search = { title: review.title, author: review.author }
      asked = true
    }
    // Neither is there for every book: no headings before listening, no list before a match.
    heard = await api.get<typeof heard>(`/api/books/${id}/headings`).catch(() => null)
    compared = review.list ? await api.get<CompareView>(`/api/books/${id}/compare-chapters?inOrder=true`).catch(() => null) : null
  }

  // The review has no events of its own: it is read again when its book or the listening changes.
  // The book panel beside the review is about this book.
  $effect(() => page.only([id]))

  $effect(() => {
    app.want(id)
    void app.books.get(id)
    void JSON.stringify(app.state?.finding)
    read()
  })

  const post = (path: string, body: Record<string, unknown> = {}) => attempt(() => api.post(`/api/books/${id}/${path}`, body))

  async function look(event: SubmitEvent) {
    event.preventDefault()
    searched = ''
    const answer = await attempt(() => api.post<{ outcome: 'found' | 'nothing' | 'unreachable' }>(`/api/books/${id}/review/search`, { title: search.title, author: search.author || undefined }))
    if (!answer) return
    searched = { found: '', nothing: 'No catalogue has a book by that title.', unreachable: "The catalogues couldn't be reached. Try again in a while." }[answer.outcome]
    read()
  }

  async function use(choice: string) {
    if (await post('review/use', { chapters: choice, title: search.title, author: search.author, match: !!review?.match })) route.go(`book/${id}`)
  }

  const headings = async (change: Record<string, unknown>) => {
    if (await post('headings', change)) read()
  }
</script>

<main class="main task" aria-label="Review">
  <div class="sub">
    <button class="btn icon plain" aria-label="Back to the library" title="Back to the library" onclick={() => route.go('')}><Icon name="back" /></button>
    <hgroup class="grow">
      <h1>Review “{review?.title || 'Untitled'}”</h1>
      {#if review}<p class="small muted">{review.author || 'No Author'}</p>{/if}
    </hgroup>
    <button class="btn" onclick={() => route.go(`book/${id}`)}>Show the Chapters</button>
  </div>
  <div class="body">
    {#if missing}
      <div class="empty"><p>There is nothing to review for this book.</p><p><button class="btn" onclick={() => route.go('')}>Back to the Library</button></p></div>
    {:else if !review}
      <p class="muted">Reading what was found…</p>
    {:else}
      {#if review.hearing}
        <section class="panel job">
          <h2>Listening for chapters…</h2>
          <p class="muted">What is found shows up here when the book has been listened to.</p>
          <p class="row"><span class="grow"></span><button class="btn danger" onclick={() => attempt(() => api.post('/api/listen/stop', { books: [id] }))}>Stop Listening</button></p>
        </section>
      {/if}

      {#if review.concerns.length}
        <section class="panel job" role="note">
          <h2>Worth a look</h2>
          <ul class="plain">{#each review.concerns as concern, index (index)}<li class="state bad"><Icon name="alert" />{concern}</li>{/each}</ul>
        </section>
      {/if}

      <section class="panel group">
        <h3>The book</h3>
        {#if review.lookingUp}
          <p class="state now" role="status"><Icon name="search" />Looking the book up…</p>
        {:else if review.match}
          <div class="line">
            <span><b>{review.match.title}</b><br /><span class="muted small">{review.match.author}{review.match.narrator ? ` · read by ${review.match.narrator}` : ''}{review.match.year ? ` · ${review.match.year}` : ''} · {review.match.source}</span></span>
            <span class="row"><button class="btn" onclick={async () => { if (await post('review/not-this-book')) read() }}>Not This Book</button></span>
          </div>
        {:else}
          <p class="muted">No catalogue match is suggested for this book.</p>
        {/if}
        {#if review.opening}
          <p class="muted small">Heard at the start: {[review.opening.title, review.opening.authors.join(', '), review.opening.narrators.length ? `read by ${review.opening.narrators.join(', ')}` : '', review.opening.edition].filter(Boolean).join(' · ') || 'nothing that names the book'}</p>
        {/if}
        <form class="line" onsubmit={look}>
          <span class="row"><input class="field" required aria-label="Title" placeholder="Title" bind:value={search.title} /><input class="field" aria-label="Author" placeholder="Author" bind:value={search.author} /></span>
          <span class="row"><button class="btn">Search the Catalogues</button></span>
        </form>
        {#if searched}<p class="state bad small" role="status">{searched}</p>{/if}
        <p class="muted small">The title and author here become the book's own when you choose its chapters below.</p>
      </section>

      <section class="panel group">
        <h3>The chapters</h3>
        <p>{review.analysed ? `${counted(review.found, 'chapter beginning')} heard in the audio. ${review.heardNote}` : (app.state?.finding?.canListen ? 'The audio has not been listened to for chapters yet.' : (app.state?.finding?.whyNot ?? 'The audio has not been listened to for chapters.'))}</p>
        {#if review.list}
          <p class="muted">{review.list.source} lists {counted(review.list.count, 'chapter')}, {review.list.length}{review.list.recording ? ` (${review.list.recording})` : ''}: {review.list.sameLength ? 'the same length as this book.' : 'not the length of this book, so its times may not fit.'}</p>
        {/if}
        <p class="row wrap">
          {#each review.options as option, index (option.id)}
            <button class="btn" class:primary={index === 0} onclick={() => use(option.id)}>{option.title}</button>
          {/each}
          <span class="grow"></span>
          {#if review.analysed && app.state?.finding?.canListen && !review.hearing}<button class="btn" title="Listen to the whole book for chapters once more" onclick={() => attempt(() => api.post('/api/listen', { books: [id], again: true }))}>Listen Again</button>{/if}
          {#if review.analysed || review.list}<button class="btn" title="Put the found chapters and the list away" onclick={async () => { if (await post('review/dont-use')) route.go('') }}>Don't Use These</button>{/if}
        </p>
      </section>

      {#if heard?.headings.length}
        {#if heard.hasSpokenTitles}
          <section class="panel group">
            <label class="line">Name chapters by the titles spoken in them<input type="checkbox" class="switch" checked={heard.spokenTitles} onchange={(event) => headings({ spokenTitles: event.currentTarget.checked })} /></label>
          </section>
        {/if}
        <table class="list panel">
          <thead><tr><th class="num">Use</th><th class="num"></th><th class="num">Begins</th><th>Heard</th><th>Name</th></tr></thead>
          <tbody>
            {#each heard.headings as heading (heading.id)}
              <tr class:off={heading.skipped}>
                <td class="num"><input type="checkbox" checked={!heading.skipped} aria-label="Use the chapter at {clock(heading.start)}" onchange={(event) => headings({ skipped: skippedAfter(heard!.headings, heading.id, !event.currentTarget.checked) })} /></td>
                <td class="num"><button class="btn icon plain" aria-label="Play from {clock(heading.start)}" title="Listen to it" onclick={() => player.play(id, Math.max(0, heading.start - 2))}><Icon name="play" /></button></td>
                <td class="num muted">{clock(heading.start)}</td>
                <td class="muted">{heading.heard}</td>
                <td><input class="name" value={heading.name ?? ''} placeholder={heading.title} aria-label="Name of the chapter at {clock(heading.start)}" onchange={(event) => headings({ names: namesAfter(heard!.headings, heading.id, event.currentTarget.value) })} /></td>
              </tr>
            {/each}
          </tbody>
        </table>
      {/if}

      {#if compared?.lines.length}
        <table class="list panel">
          <caption>This book's chapters beside {compared.source}'s</caption>
          <thead><tr><th class="num">Begins</th><th>This book</th><th class="num">Begins</th><th>{compared.source}</th><th class="num">Apart</th><th class="num"></th></tr></thead>
          <tbody>
            {#each compared.lines as line, index (index)}
              <tr>
                <td class="num muted">{line.ours ? clock(line.ours.start) : ''}</td>
                <td>{line.ours?.title ?? ''}</td>
                <td class="num muted">{line.theirs ? clock(line.theirs.start) : ''}</td>
                <td class:muted={line.sameName}>{line.theirs?.title ?? ''}</td>
                <td class="num muted">{line.offset === null ? '' : `${line.offset > 0 ? '+' : ''}${Math.round(line.offset)} s`}</td>
                <td class="num">{#if line.theirs && !line.ours}<button class="btn" title="Begin a chapter here in this book" onclick={async () => { if (await post('compare-chapters/add', { index: line.theirs!.index })) read() }}>Add</button>{/if}</td>
              </tr>
            {/each}
          </tbody>
        </table>
      {/if}
    {/if}
  </div>
</main>
