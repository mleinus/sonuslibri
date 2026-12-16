<script lang="ts">
  // Import CD: the disc in the drive, what it will become, and its import as it runs.
  import { api } from '../lib/api'
  import { attempt } from '../lib/actions'
  import { app } from '../lib/app.svelte'
  import { drives } from '../lib/drives.svelte'
  import { discDots, sessionDots, discStage, type DiscDot, headline, type DiscSession, type DiscTrack } from '../lib/discs'
  import { counted } from '../lib/format'
  import { page } from '../lib/page.svelte'
  import { route } from '../lib/route.svelte'
  import Icon from '../ui/Icon.svelte'

  const discs = $derived(app.state?.discs)
  const rips = $derived(app.state?.rips ?? [])
  const stage = $derived(discs ? discStage(discs, rips, drives.names.length > 0) : 'noDrive')
  drives.read()
  const session = $derived(discs?.session ?? null)
  const books = $derived(app.state?.library.books ?? [])
  // The server may hold an empty book of its own for the disc; until it has a name it is a new book.
  const into = $derived(books.find((book) => book.id === session?.target && (book.title || book.chapters > 0)))
  const included = $derived(session?.tracks.filter((track) => track.include).length ?? 0)
  const bookOf = (id: string | undefined) => books.find((book) => book.id === id)?.title || 'a book'

  const ask = (path: string, body: Record<string, unknown> = {}) => attempt(() => api.post(`/api/discs/${path}`, body))
  const set = (change: Partial<Record<keyof DiscSession | 'disc' | 'tracks', unknown>>) => ask('session', change)
  const track = (one: DiscTrack, change: Partial<DiscTrack>) => set({ tracks: [{ number: one.number, ...change }] })

  // A disc still to come can be clicked: the one in the drive is that one.
  const choosing = $derived(!!session && !session.importing && !session.working)

  // Importing may want a second yes (a disc that looks already imported, say): the server says so.
  async function start() {
    const answer = await attempt(() => api.post<{ askAgain: boolean; askAgainText: string }>('/api/discs/confirm'))
    if (!answer?.askAgain) return
    page.asking = { title: 'Import this disc?', message: answer.askAgainText, button: 'Import', run: () => ask('rip') }
  }

  const rip = (path: string, key: string) => attempt(() => api.post(`/api/rips/${encodeURIComponent(key)}/${path}`))
  const setting = (key: string, value: unknown) => attempt(() => api.put(`/api/settings/${key}`, { value }))

  // Whether chapters are found while a disc is imported is one of the program's settings.
  let listens = $state<boolean | null>(null)
  api.get<{ sections: { groups: { settings: { key: string; value: unknown }[] }[] }[] }>('/api/settings').then((view) => {
    const found = view.sections.flatMap((section) => section.groups).flatMap((group) => group.settings).find((one) => one.key === 'listenWhileRipping')
    listens = found ? !!found.value : null
  }, () => {})
</script>

{#snippet discRow(dots: DiscDot[], choose: boolean)}
  {#if dots.length > 1}
    <ol class="set" aria-label="Discs of the set">
      {#each dots as dot (dot.number)}
        {#if choose && dot.state === 'todo'}
          <li class="todo"><button aria-label={`The disc in the drive is disc ${dot.number}`} title={`The disc in the drive is disc ${dot.number}`} onclick={() => set({ disc: dot.number })}>{dot.number}</button></li>
        {:else}
          <li class={dot.state} aria-current={dot.state === 'now' ? 'step' : undefined} aria-label={`Disc ${dot.number}, ${{ done: 'imported', now: 'this one', todo: 'still to come' }[dot.state]}`} title={`Disc ${dot.number}: ${{ done: 'imported', now: 'this one', todo: 'still to come' }[dot.state]}`}>
            {#if dot.state === 'done'}<Icon name="check" />{:else}{dot.number}{/if}
          </li>
        {/if}
      {/each}
    </ol>
  {/if}
{/snippet}

<main class="main task" aria-label="Import CD">
  <div class="sub">
    <button class="btn icon plain" aria-label="Back to the library" title="Back to the library" onclick={() => route.go('')}><Icon name="back" /></button>
    <hgroup class="grow">
      <h1>Import CD</h1>
      {#if drives.names.length}<p class="small muted">{drives.names.join(', ')}</p>{/if}
    </hgroup>
    {#if stage === 'importing' && discs?.set}<button class="btn" title="Stop waiting for the set's other discs" onclick={() => ask('end-set')}>End the Set Here</button>{/if}
    {#if stage !== 'noDrive'}
      <button class="btn" disabled={stage === 'importing' || !session} onclick={() => ask('eject')}><Icon name="eject" />Eject</button>
    {/if}
  </div>
  <div class="body">
    {#if stage === 'noDrive'}
      <div class="empty">
        <h2>No CD drive</h2>
        <p>SonusLibri has no drive it may use on this server. Drives are switched on in Settings.</p>
        <p><button class="btn" onclick={() => route.go('settings/cds')}>Open Settings</button></p>
      </div>
    {:else if stage === 'empty'}
      <div class="empty">
        <h2>{discs?.lines?.[0] ?? 'Put an audio CD in the drive'}</h2>
        <p>{discs?.lines?.[1] ?? 'It shows up here by itself.'}</p>
        <p><button class="btn" title="Have the server look at its drive again" onclick={() => ask('recheck')}>Re-check</button></p>
      </div>
    {/if}

    {#each rips as running (running.discKey ?? running.title)}
      <section class="panel job">
        <h2>{running.title}</h2>
        <p class="muted">{running.step}{running.timeLeft ? ` · ${running.timeLeft}` : ''}</p>
        <progress value={running.fraction} aria-label="How far the disc is"></progress>
        <p class="row">
          {#if running.bookID}<button class="btn" onclick={() => route.go(`book/${running.bookID}`)}>Show the Book</button>{/if}
          <span class="grow"></span>
          {#if running.discKey}<button class="btn danger" disabled={running.canceled} onclick={() => rip('stop', running.discKey!)}>{running.canceled ? 'Stopping…' : 'Stop'}</button>{/if}
        </p>
      </section>
    {/each}

    {#if discs?.set}
      <section class="panel job">
        <h2>A set is being imported into “{bookOf(discs.set.book)}”</h2>
        {@render discRow(discDots(discs.set.count, discs.set.done, session && session.target === discs.set.book ? [...discs.set.ripping, session.number] : discs.set.ripping), choosing && session?.target === discs.set.book)}
        {#if discs.set.remaining.length}
          <p class="muted">Still to come: {discs.set.remaining.length === 1 ? 'disc' : 'discs'} {discs.set.remaining.join(', ')}. Put in any of them when the drive is free.</p>
        {:else}
          <p class="muted">Every disc of the set has been put in.</p>
        {/if}
      </section>
    {/if}

    {#if session && !session.importing}
      <section class="panel found">
        <div class="art" aria-hidden="true"><Icon name="disc" /></div>
        <div class="what">
          <p class="muted">A disc is in the drive</p>
          <h2>{headline(session)}</h2>
          <p class="muted">
            {counted(included, 'track')}{included < session.tracks.length ? ` of ${session.tracks.length}` : ''}{session.discLabel ? ` · ${session.discLabel}` : ''}.
            {into ? `It goes into “${into.title || 'Untitled'}”.` : 'It becomes a new book.'}
          </p>
          {#if discs?.set?.book !== session.target}{@render discRow(sessionDots(session), choosing)}{/if}
          {#if session.working}<p class="state now small" role="status"><Icon name="search" />{session.trying ? `Asking ${session.trying}…` : 'Looking the disc up…'}</p>{/if}
          {#if session.error}<p class="state bad small" role="alert"><Icon name="alert" />{session.error}</p>{/if}
          <p class="row">
            <button class="btn primary large" disabled={!session.canImport || session.working} onclick={start}><Icon name="disc" />Import Disc</button>
            <button class="btn" disabled={session.working} title="Look at the drive again, and the disc up in the databases and catalogues again" onclick={() => ask('recheck')}>Re-check</button>
          </p>
        </div>
      </section>

      <section class="panel group">
        <h3>What it is</h3>
        {#if session.matches.length}
          <label class="line">Found as
            <select class="field" onchange={(event) => set({ chosen: event.currentTarget.value || null })}>
              <option value="" selected={!session.chosen}>None of these</option>
              {#each session.matches as match (match.id)}
                <option value={match.id} selected={match.id === session.chosen}>{match.album} — {match.artist}{match.year ? `, ${match.year}` : ''} ({match.service})</option>
              {/each}
            </select>
          </label>
        {/if}
        <label class="line">Goes into
          <select class="field" onchange={(event) => set({ target: event.currentTarget.value })}>
            <option value="new" selected={!into}>A new book</option>
            {#each books as book (book.id)}<option value={book.id} selected={book.id === session.target}>{book.title || 'Untitled'}</option>{/each}
          </select>
        </label>
        <label class="line">Title<input class="field" value={session.title} onchange={(event) => set({ title: event.currentTarget.value })} /></label>
        <label class="line">Author<input class="field" value={session.author} onchange={(event) => set({ author: event.currentTarget.value })} /></label>
        <label class="line">Read by<input class="field" value={session.narrator} onchange={(event) => set({ narrator: event.currentTarget.value })} /></label>
        <div class="line">Disc
          <span class="row">
            <input class="field short" type="number" min="1" max="999" value={session.number} aria-label="Disc number" onchange={(event) => set({ disc: event.currentTarget.valueAsNumber })} />
            of
            <input class="field short" type="number" min="1" max="999" value={session.discCount} aria-label="Discs in the set" placeholder="?" onchange={(event) => set({ discCount: event.currentTarget.value || null })} />
          </span>
        </div>
        {#if session.editions.length || session.findingEditions || session.editionNote}
          <label class="line">Edition
            <select class="field" disabled={session.findingEditions} onchange={(event) => set({ edition: event.currentTarget.value || null })}>
              <option value="" selected={!session.edition}>{session.findingEditions ? 'Looking for editions…' : 'Not chosen'}</option>
              {#each session.editions as edition (edition.id)}
                <option value={edition.id} selected={edition.id === session.edition}>{edition.title} — {edition.author}{edition.narrator ? `, read by ${edition.narrator}` : ''}{edition.year ? `, ${edition.year}` : ''} ({edition.source})</option>
              {/each}
            </select>
          </label>
          {#if session.editionNote}<p class="muted small">{session.editionNote}</p>{/if}
        {/if}
        <p class="row"><button class="btn" disabled={session.findingEditions || !session.title} title="Search the book catalogues for this title" onclick={() => ask('find-editions', { title: session.title, author: session.author })}>Find Editions</button></p>
      </section>

      <section class="panel group">
        <h3>How it is imported</h3>
        <label class="line">Start by itself when a disc goes in<input type="checkbox" class="switch" checked={session.unattended} onchange={(event) => set({ unattended: event.currentTarget.checked })} /></label>
        {#if listens !== null}
          <label class="line">Find chapters while importing<input type="checkbox" class="switch" checked={listens} onchange={(event) => { listens = event.currentTarget.checked; setting('listenWhileRipping', listens) }} /></label>
        {/if}
        <label class="line">Keep an exact copy (Apple Lossless)<input type="checkbox" class="switch" checked={session.lossless} onchange={(event) => set({ lossless: event.currentTarget.checked })} /></label>
        <label class="line">Import the whole disc as one file<input type="checkbox" class="switch" checked={session.asSingleFile} onchange={(event) => set({ asSingleFile: event.currentTarget.checked })} /></label>
      </section>

      <table class="list panel">
        <thead><tr><th class="num">Import</th><th class="num">#</th><th>Track</th></tr></thead>
        <tbody>
          {#each session.tracks as one (one.number)}
            <tr>
              <td class="num"><input type="checkbox" checked={one.include} aria-label="Import track {one.number}" onchange={(event) => track(one, { include: event.currentTarget.checked })} /></td>
              <td class="num muted">{one.number}</td>
              <td><input class="name" value={one.name} aria-label="Name of track {one.number}" onchange={(event) => track(one, { name: event.currentTarget.value })} /></td>
            </tr>
          {/each}
        </tbody>
      </table>
    {/if}

    {#if discs?.waiting.length}
      <section class="panel group">
        <h3>Imported half way</h3>
        {#each discs.waiting as half (half.key)}
          <div class="line">
            <span><b>{half.label}</b><br /><span class="muted small">{half.progress} · {bookOf(half.book)}</span></span>
            <span class="row">
              <button class="btn" title="Needs the disc in the drive" onclick={() => rip('continue', half.key)}>Continue</button>
              <button class="btn danger" onclick={() => (page.asking = { title: `Discard what was imported of “${half.label}”?`, message: 'The tracks read so far are thrown away. The disc can be imported again from the start.', button: 'Discard', danger: true, run: () => rip('discard', half.key) })}>Discard</button>
            </span>
          </div>
        {/each}
      </section>
    {/if}
  </div>
</main>
