<script lang="ts">
  // The book panel: the selected book's next step, cover, checklist, details and audiobook.
  import { api } from '../lib/api'
  import { attempt, can, choosePicture, create, perform, remove, setCover } from '../lib/actions'
  import { app } from '../lib/app.svelte'
  import { doubtNote, doubtText } from '../lib/discs'
  import { clock, counted, size } from '../lib/format'
  import { page } from '../lib/page.svelte'
  import Cover from './Cover.svelte'
  import Details from './Details.svelte'
  import Icon from './Icon.svelte'
  import Making from './Making.svelte'

  let { element = $bindable() }: { element?: HTMLElement } = $props()

  const book = $derived(page.one)
  const view = $derived(book ? app.books.get(book.id) : undefined)
  const marks = { done: 'done', attention: 'alert', part: 'half', todo: 'circle', waiting: 'circle', busy: 'wave', review: 'wave' }
  const said = { done: 'Done', attention: 'Needs attention', part: 'Some missing', todo: 'Not done', waiting: 'Waiting', busy: 'Being analysed', review: 'Waiting for you' }
  let over = $state(false)

  $effect(() => {
    if (book) app.want(book.id)
  })

  const discs = $derived(Object.keys(view?.book.discLengths ?? {}).map(Number).sort((a, b) => a - b))

  async function pick() {
    const picture = await choosePicture()
    if (picture && book) setCover(book.id, picture)
  }

  function dropped(event: DragEvent) {
    event.preventDefault()
    event.stopPropagation()
    over = false
    const picture = [...(event.dataTransfer?.files ?? [])].find((file) => file.type.startsWith('image/'))
    if (picture && book) setCover(book.id, picture)
    else page.say('A cover is a JPEG or PNG picture.')
  }
</script>

<aside class="inspect" aria-label="Book details" bind:this={element}>
  {#if book}
    <div class="next">
      {#if can(book.nextStep)}
        {@const step = book.nextStep}
        <button class="btn primary large" onclick={() => perform(step, book)}>{step.title}</button>
      {/if}
    </div>
    <button class="well" class:over title="Drop a cover here, or click to choose a picture" aria-label={book.cover ? 'Change the cover' : 'Choose a cover'}
      onclick={pick} ondragover={(event) => { event.preventDefault(); event.stopPropagation(); over = true }} ondragleave={() => (over = false)} ondrop={dropped}>
      <Cover id={book.id} title={book.title} picture={book.cover} />
    </button>
    <div class="who">
      <h2>{book.title || 'Untitled'}</h2>
      <p>{book.author || 'No Author'}</p>
      <p class="small muted">{clock(book.seconds)} · {counted(book.chapters, 'chapter')}{book.discs ? ` · ${counted(book.discs, 'CD')}` : ''}</p>
      {#if book.cover}<p><button class="link small" onclick={() => attempt(() => api.del(`/api/books/${book.id}/cover`))}>Remove Cover</button></p>{/if}
    </div>

    <section>
      <header><h3>Checklist</h3></header>
      <ul class="checklist">
        {#each book.checklist as line (line.text)}
          {@const action = line.action}
          <li data-state={line.state}>
            <span role="img" aria-label={said[line.state]}><Icon name={marks[line.state]} /></span>
            <span>{line.text}</span>
            {#if can(action)}<button class="link" onclick={() => perform(action, book)}>{action.title}</button>{/if}
          </li>
        {/each}
      </ul>
    </section>

    {#if view}
      <section>
        <header><h3>Details</h3><button class="link small" onclick={() => page.lookUp(book)}>Fetch Metadata…</button></header>
        {#key book.id}<Details {book} {view} />{/key}
      </section>

      {#if discs.length}
        <section>
          <header><h3>Discs</h3></header>
          <ul class="discs">
            {#each discs as disc (disc)}
              {@const check = view.book.discChecks?.[disc]}
              <li>
                <span class="state {check?.level === 'severe' ? 'bad' : check?.level === 'minor' ? 'warn' : 'good'}"><Icon name={check && check.level !== 'good' ? 'alert' : 'done'} /></span>
                <span>Disc {disc}</span>
                <span class="muted note" title={check?.tracks?.map((one) => `Track ${one.track}: ${doubtText(one)}`).join('\n') ?? check?.notes.join('\n')}>{doubtNote(check)}</span>
                <span class="muted">{clock(view.book.discLengths?.[disc] ?? 0)}</span>
              </li>
            {/each}
          </ul>
        </section>
      {/if}

      <section>
        <header><h3>Audiobook</h3></header>
        <dl>
          <dt>Length</dt><dd>{clock(view.seconds)}</dd>
          <dt>Files</dt><dd>{counted(view.parts.length, 'file')}</dd>
          <dt>Quality</dt><dd>{view.audio}{#if view.audioNote}<br /><span class="small muted">{view.audioNote}</span>{/if}</dd>
          <dt>Size</dt><dd>about {size(view.estimatedBytes)}</dd>
        </dl>
        <Making {view} />
      </section>
    {/if}
  {:else if page.picked.length > 1}
    <div class="none">
      <h2>{page.picked.length} books selected</h2>
      <p class="row">
        <button class="btn" onclick={() => create(page.picked.filter((one) => one.chapters > 0 && !one.queued && !one.creating))}>Create Audiobooks</button>
        <button class="btn danger" onclick={() => remove(page.picked)}>Remove</button>
      </p>
    </div>
  {:else}
    <div class="none"><p class="muted">No book selected</p></div>
  {/if}
</aside>

<style>
  .well { display: block; cursor: pointer; }
  .well.over { outline: 3px solid var(--accent); outline-offset: 2px; }
  .none { display: grid; justify-items: center; gap: 12px; padding-top: 80px; text-align: center; }
  .none h2 { font-size: 16px; font-weight: 650; }
  .discs li { display: flex; align-items: center; gap: 8px; padding: 3px 0; }
  .discs .note { flex: 1; min-width: 0; overflow: hidden; text-overflow: ellipsis; white-space: nowrap; }
</style>
