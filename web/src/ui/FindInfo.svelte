<script lang="ts">
  // Fetch Metadata, as on the Mac: the books the catalogues found on the left, and on the
  // right what each detail of the book would become, the cover, and the chapter lists beside
  // the book's own chapters. Clicking a book also ticks the same book in the other catalogues
  // that have something the book lacks; ticking more combines them, detail by detail. As Fetch
  // Chapters (from Edit Chapters) only the catalogues with chapter lists are searched, one book
  // is picked at a time, and only its chapters are used.
  import { onMount, untrack } from 'svelte'
  import ChapterBars from './ChapterBars.svelte'
  import ChapterCompare from './ChapterCompare.svelte'
  import HelpPanel from './HelpPanel.svelte'
  import Icon from './Icon.svelte'
  import { Navigator, topics } from '../lib/help.svelte'
  import { api } from '../lib/api'
  import { closesAway } from '../lib/menu'
  import { attempt } from '../lib/actions'
  import { all, chapterNote, fieldOrder, keep, leftOutNote, recordingLabel, resolved, short, sourceNames, type Comparison, type Found, type Picked, type Search } from '../lib/found'
  import { page } from '../lib/page.svelte'
  import { route } from '../lib/route.svelte'
  import type { SettingsView, Setting } from '../lib/settings'
  import type { BookSummary } from '../lib/types'

  let { book, chaptersOnly = false }: { book: BookSummary; chaptersOnly?: boolean } = $props()

  // The dialog is made anew for each book, so the search starts from the book it opened for.
  let query = $state(untrack(() => [book.title, book.author].filter(Boolean).join(' ')))
  let searching = $state(false)
  let search = $state<Search | null>(null)
  let ticked = $state<string[]>([])
  /// The same book in catalogues the last click left unticked: nothing they have is missing
  /// from the book. One is ticked after all if its full details turn out to fill a gap.
  let leftOut = $state<string[]>([])
  let ticks = 0
  let recordings = $state<Record<string, string>>({})
  let found = $state<Found | null>(null)
  let loading = $state(false)
  /// The source chosen for a detail in its menu; the rest follow the server's suggestion.
  let choice = $state<Record<string, string>>({})
  /// The chapter switches as ticked; null follows what the list would do to the book.
  let timesChoice = $state<boolean | null>(null)
  let namesChoice = $state<boolean | null>(null)
  let applying = $state(false)
  let catalogues = $state<Setting | null>(null)
  let chapterCatalogues = $state<string[]>([])
  let comparison = $state<Comparison | null>(null)

  const close = () => (page.lookingUp = null)
  const url = $derived(`/api/books/${book.id}`)
  const picture = (result: string) => `${url}/found/picture?result=${encodeURIComponent(result)}`

  const selected = $derived(found?.picked ?? [])
  const unticked = $derived((search?.results ?? []).filter((result) => leftOut.includes(result.id)).map((result) => result.source))
  const fields = fieldOrder.filter((field) => field !== 'Chapters')
  const take = (field: string) => (found ? resolved(field, found, choice) : null)
  const missingToFill = $derived(found ? found.missing.filter((field) => take(field) !== null) : [])
  const listed = $derived(selected.filter((one) => one.offers.includes('Chapters')))
  const chapterSource = $derived(listed.find((one) => one.result.id === take('Chapters')))
  const useTimes = $derived(timesChoice ?? (chapterSource ? chapterSource.chapterUse !== 'rename' : false))
  const useNames = $derived(namesChoice ?? true)
  // A list that would change the number of chapters is only used when chosen: say so.
  const keptList = $derived(!chapterSource && !choice.Chapters ? listed.find((one) => one.chapterUse === 'keep' && one.chapterCount > 0) : undefined)
  /// The catalogues the menu offers (in Fetch Chapters, those with chapter lists), and those of
  /// them a search asks.
  const offered = $derived((catalogues?.choices ?? []).filter((one) => !chaptersOnly || chapterCatalogues.includes(String(one.value))))
  const searched = $derived(catalogues ? ((catalogues.value as string[]) ?? []).filter((name) => offered.some((one) => one.value === name)) : [])

  function candidates(field: string): Picked[] {
    return selected.filter((one) => one.values?.[field])
  }

  async function find(event?: SubmitEvent) {
    event?.preventDefault()
    const words = query.trim()
    if (!words) return
    searching = true
    const answer = await attempt(() => api.post<Search>(`${url}/find`, { query: words, chaptersOnly }))
    searching = false
    if (!answer) return
    search = answer
    tick([])
  }

  /// Ticks these results, in the order the list has them; their details are loaded.
  /// `leaving` are those a click left unticked.
  function tick(ids: Iterable<string>, leaving: string[] = []) {
    const on = new Set(ids)
    ticked = (search?.results ?? []).filter((result) => on.has(result.id)).map((result) => result.id)
    leftOut = leaving
    ticks++
    comparison = null
    load()
  }

  /// A plain click picks the book and the same book in the other catalogues that have
  /// something it lacks; ⌘, Ctrl or ⇧ adds or takes away just this one, as the tick box does.
  /// A search answer can leave out what a catalogue's book has (AudioSilo's readers and
  /// chapters), so the ones left unticked are looked at whole, and ticked if they fill a gap
  /// after all, unless the ticks were changed meanwhile.
  async function clicked(id: string, event: MouseEvent) {
    if (chaptersOnly) {
      // One book's list at a time: picking the book is choosing its list.
      choice = { Chapters: id }
      return tick([id])
    }
    if (event.metaKey || event.ctrlKey || event.shiftKey) return toggle(id)
    const others = search?.more?.[id] ?? []
    tick(search?.same[id] ?? [id], others)
    if (!others.length) return
    const turn = ticks
    const answer = await attempt(() => api.post<{ fills: string[] }>(`${url}/found/fills`, { results: others }))
    if (turn !== ticks || !answer?.fills.length) return
    tick([...ticked, ...answer.fills], others.filter((one) => !answer.fills.includes(one)))
  }

  function toggle(id: string) {
    tick(ticked.includes(id) ? ticked.filter((one) => one !== id) : [...ticked, id])
  }

  let asked = 0
  async function load() {
    const ids = [...ticked]
    const turn = ++asked
    if (!ids.length) {
      found = null
      loading = false
      return
    }
    loading = true
    const answer = await attempt(() => api.post<Found>(`${url}/found`, { results: ids, recordings: { ...recordings } }))
    if (turn !== asked) return
    loading = false
    if (answer) found = answer
  }

  function chooseRecording(result: string, recording: string) {
    recordings[result] = recording
    comparison = null
    load()
  }

  /// The choices still about ticked results: one about a book untucked since is left out.
  const choices = () => Object.fromEntries(Object.entries(choice).filter(([, from]) => from === keep || from === all || ticked.includes(from)))

  async function apply(missingOnly: boolean) {
    applying = true
    const asking = {
      results: ticked, recordings, take: choices(), missingOnly,
      ...(namesChoice === null ? {} : { useNames: namesChoice }), ...(timesChoice === null ? {} : { useTimes: timesChoice }),
    }
    const answer = await attempt(() => api.post<{ sources: Record<string, string> }>(`${url}/use-found`, asking))
    applying = false
    if (!answer) return
    const from = sourceNames(Object.values(answer.sources))
    page.say(from ? `Details taken from ${from}.` : 'Nothing was changed: the book had everything chosen already.', !!from)
    close()
  }

  /// Fetch Chapters' Use Chapters: the book's chapters as ticked, its details left alone.
  async function useChapters() {
    const source = chapterSource
    if (!source) return
    applying = true
    const take = Object.fromEntries(fieldOrder.map((field) => [field, field === 'Chapters' ? source.result.id : keep]))
    const answer = await attempt(() => api.post<{ sources: Record<string, string> }>(`${url}/use-found`,
      { results: [source.result.id], recordings, take, missingOnly: false, useNames, useTimes, chaptersOnly: true }))
    applying = false
    if (!answer) return
    const from = answer.sources.Chapters
    page.say(from ? `Chapters taken from ${from}.` : 'The chapters were left as they were.', !!from)
    close()
  }

  async function compare() {
    if (!chapterSource) return
    const answer = await attempt(() => api.post<{ comparison: Comparison }>(`${url}/found/compare`,
      { result: chapterSource.result.id, recording: chapterSource.recording, inOrder: !useTimes }))
    comparison = answer?.comparison ?? null
  }

  async function addChapter(index: number) {
    if (!chapterSource) return
    if (await attempt(() => api.post(`${url}/found/add-chapter`, { result: chapterSource.result.id, recording: chapterSource.recording, index }))) {
      await Promise.all([compare(), load()])
    }
  }

  async function searches(name: string, on: boolean) {
    if (!catalogues) return
    const all = (catalogues.value as string[]) ?? []
    const value = on ? [...all, name] : all.filter((one) => one !== name)
    if (await attempt(() => api.put('/api/settings/searchCatalogues', { value }))) catalogues.value = value
  }

  function preferredSources() {
    close()
    route.go('settings/bookInfo')
  }

  onMount(() => {
    find()
    api.get<SettingsView>('/api/settings').then(
      (view) => {
        catalogues = view.searchCatalogues ?? null
        chapterCatalogues = view.chapterCatalogues ?? []
      },
      () => (catalogues = null),
    )
  })

  function modal(dialog: HTMLDialogElement) {
    dialog.showModal()
  }

  // Help beside the dialog: the dialog keeps the page busy, so help opens inside it.
  let helping = $state<Navigator | null>(null)
  let helpButton = $state<HTMLButtonElement>()

</script>

<dialog class="ask fetch" use:modal onclose={close} aria-labelledby="fetch-title">
  <div class="ask-head">
    <h2 id="fetch-title">{chaptersOnly ? 'Fetch Chapters' : 'Fetch Metadata'}</h2>
    <button class="btn icon plain" bind:this={helpButton} aria-label="Help for {chaptersOnly ? 'Fetch Chapters' : 'Fetch Metadata'}" title="Help for {chaptersOnly ? 'Fetch Chapters' : 'Fetch Metadata'}" aria-pressed={!!helping}
      onclick={() => (helping = helping ? null : new Navigator(chaptersOnly ? topics.fetchChapters : topics.fetchMetadata))}><Icon name="help" /></button>
  </div>
  <p class="small">{chaptersOnly
    ? 'Only the words you search for are sent. Pick a book to see its chapters beside yours, then use its times, its names or both.'
    : 'Only the words you search for are sent. Clicking a book also ticks the same book in the other catalogues that have details this book lacks; tick or untick books to choose what is combined.'}</p>
  <form class="query" onsubmit={find}>
    <input class="field" type="search" maxlength="500" aria-label="Search for, title and author" placeholder="Title and author" bind:value={query} />
    {#if offered.length}
      {@const count = searched.length}
      <details class="menu" {@attach closesAway}>
        <summary class="btn" title="Which catalogues are searched, and which one each detail is taken from by default">
          {count === 0 ? 'No Catalogue' : count === offered.length ? 'All Catalogues' : `${count} of ${offered.length} Catalogues`}<Icon name="down" />
        </summary>
        <div class="panel">
          {#each offered as one (one.value)}
            <label><input type="checkbox" checked={searched.includes(String(one.value))} onchange={(event) => searches(String(one.value), event.currentTarget.checked)} />{one.label}</label>
          {/each}
          <hr />
          <button type="button" class="link" onclick={preferredSources}>Preferred Sources…</button>
        </div>
      </details>
    {/if}
    <button class="btn" disabled={!query.trim() || searching || (catalogues !== null && searched.length === 0)}>Search</button>
  </form>

  <div class="panes" class:chosen={ticked.length > 0}>
    <section class="results" aria-label="Books found" aria-busy={searching}>
      {#if searching}
        <div class="none"><span class="spinner" aria-hidden="true"></span><p>Searching…</p></div>
      {:else if !search?.results.length}
        <div class="none">
          <Icon name="search" />
          <h3>{catalogues && !searched.length ? 'No Catalogue Chosen' : search ? 'No Books Found' : 'Search the Catalogues'}</h3>
          <p>{catalogues && !offered.length ? 'No catalogue that is switched on has chapter lists. Turn AudioSilo or Audible on in Settings → Metadata.'
              : catalogues && !searched.length ? 'Turn on at least one catalogue to search.'
              : search ? 'Check the spelling, or try the title alone.' : 'Type a title and author, then Search.'}</p>
          {#each search?.problems ?? [] as problem, index (index)}<p class="small">{problem}</p>{/each}
        </div>
      {:else}
        <ul>
          {#each search.results as result (result.id)}
            {@const on = ticked.includes(result.id)}
            <li class:on>
              {#if !chaptersOnly}
                <input type="checkbox" checked={on} onchange={() => toggle(result.id)} aria-label="Use the details of {result.title} from {result.source}"
                       title={on ? "Don't use this book's details" : "Also use this book's details"} />
              {/if}
              <button type="button" class="pick" onclick={(event) => clicked(result.id, event)} aria-pressed={on}>
                <span class="thumb">{#if result.thumbnailURL || result.coverURL}<img src={picture(result.id)} alt="" loading="lazy" onerror={(event) => event.currentTarget.remove()} />{/if}</span>
                <span>
                  <b>{result.title}</b>
                  <span class="muted small">{search.lines[result.id]}</span>
                  <span class="source">{result.source}</span>
                </span>
              </button>
            </li>
          {/each}
        </ul>
        {#each search.problems as problem, index (index)}<p class="state warn small" role="status">{problem}</p>{/each}
      {/if}
    </section>

    <section class="detail" aria-label="What can be copied" aria-busy={loading}>
      {#if !ticked.length}
        <div class="none">
          <Icon name="books" />
          <h3>No Book Chosen</h3>
          <p>{chaptersOnly ? 'Pick a book to see its chapters beside yours.' : 'Pick a book to see what can be copied.'}</p>
        </div>
      {:else if !found}
        <p class="loading muted small"><span class="spinner" aria-hidden="true"></span>Loading details…</p>
      {:else}
        {#if !chaptersOnly}
          <p class="muted small">
            {selected.length > 1
              ? `Combining ${selected.length} books from ${sourceNames(selected.map((one) => one.result.source))}. Each detail below shows where it comes from; pick another source in its menu.`
              : `Details from ${selected[0]?.result.source}. Tick more books on the left to combine catalogues.`}
          </p>
          {#if unticked.length}
            <p class="muted small">{leftOutNote(unticked)}</p>
          {/if}
          <div class="fields">
            {#each fields as field (field)}
              {@const from = candidates(field)}
              {@const chosen = take(field)}
              <label for="from-{field}">{field}:</label>
              <div class="value">
                <select id="from-{field}" class="field" disabled={!from.length} value={chosen ?? keep} onchange={(event) => (choice[field] = event.currentTarget.value)}>
                  <option value={keep}>{found.missing.includes(field) ? 'Leave empty' : 'Keep current'}</option>
                  {#if field === 'Genres' && from.length > 1}<option value={all}>All selected books combined</option>{/if}
                  {#each from as one (one.result.id)}<option value={one.result.id}>{one.result.source}: {short(one.values?.[field] ?? '')}</option>{/each}
                </select>
                {#if field === 'Description' && chosen}
                  <p class="described muted small">{selected.find((one) => one.result.id === chosen)?.values?.Description}</p>
                {/if}
                {#if field === 'Cover' && chosen}
                  <span class="thumb large"><img src={picture(chosen)} alt="The cover from {selected.find((one) => one.result.id === chosen)?.result.source}" onerror={(event) => event.currentTarget.remove()} /></span>
                {/if}
              </div>
            {/each}
          </div>
          {#if loading}<p class="loading muted small"><span class="spinner" aria-hidden="true"></span>Loading details…</p>{/if}

          <hr />
        {/if}
        {#if !listed.length}
          {#if found.ours.length}<ChapterBars ours={found.ours} />{/if}
          <p class="muted small">
            {chaptersOnly ? `${selected[0]?.result.source} has no recording of this book with a chapter list.`
              : search?.chapterSources.length
              ? `Chapter names and times come from ${sourceNames(search.chapterSources)}; select a book found there to use them.`
              : 'No catalogue that is switched on has chapter names and times.'}
          </p>
        {:else}
          <div class="fields">
            {#if !chaptersOnly}
              <label for="from-Chapters">Chapters:</label>
              <select id="from-Chapters" class="field" value={chapterSource?.result.id ?? keep} onchange={(event) => { choice.Chapters = event.currentTarget.value; comparison = null }}>
                <option value={keep}>Keep current</option>
                {#each listed as one (one.result.id)}<option value={one.result.id}>{one.result.source}: {one.result.title}</option>{/each}
              </select>
            {/if}
            {#if chapterSource}
              <label for="recording">Recording:</label>
              <select id="recording" class="field" value={chapterSource.recording} onchange={(event) => chooseRecording(chapterSource.result.id, event.currentTarget.value)}>
                {#each chapterSource.result.recordings as recording (recording.id)}<option value={recording.id}>{recordingLabel(recording)}</option>{/each}
              </select>
            {/if}
          </div>
          {#if !chapterSource}
            {#if found.ours.length}<ChapterBars ours={found.ours} />{/if}
            {#if keptList}
              <p class="muted small">{keptList.result.source}'s list has {keptList.chapterCount} chapters and the book has {found.ours.length}, so the book's own chapters are kept. Choose {keptList.result.source} above to replace them with its list.</p>
            {/if}
          {:else if !chapterSource.chapters.length}
            <p class="muted small">This recording has no chapter list.</p>
          {:else}
            {@const source = chapterSource.result.source}
            <div class="bars">
              <ChapterBars ours={found.ours} theirs={chapterSource.chapters} {source} off={chapterSource.offTimes} />
              <button type="button" class="btn compact" popovertarget="compare" disabled={!found.ours.length}
                      title="See {source}'s chapter names beside yours, with where each starts and how far apart they are">Compare Chapter Names…</button>
            </div>
            <div class="switches">
              <label title="Cut the book into chapters where {source}'s list says they start"><input type="checkbox" checked={useTimes} onchange={(event) => { timesChoice = event.currentTarget.checked; comparison = null }} />Use times from {source}</label>
              <label title={useTimes ? `Name the chapters as ${source}'s list does` : `Put ${source}'s names on your chapters in order, keeping your times`}><input type="checkbox" checked={useNames} onchange={(event) => (namesChoice = event.currentTarget.checked)} />Use names from {source}</label>
            </div>
            <p class="muted small">{chapterNote(chapterSource.chapters, found.ours.length, found.duration, useTimes, useNames)}</p>
            <div id="compare" class="compare-pop" popover ontoggle={(event) => { if (event.newState === 'open') compare() }}>
              {#if comparison}
                <ChapterCompare {comparison} inOrder={!useTimes} add={addChapter} />
              {:else}
                <p class="loading muted small"><span class="spinner" aria-hidden="true"></span>Comparing…</p>
              {/if}
              <p class="row"><button class="btn" popovertarget="compare" popovertargetaction="hide">Done</button></p>
            </div>
          {/if}
        {/if}
      {/if}
    </section>
  </div>

  <p class="row">
    <button class="btn" onclick={close}>Cancel</button>
    {#if chaptersOnly}
      <button class="btn primary" disabled={!found || applying || loading || !chapterSource?.chapters.length || !found.ours.length || (!useTimes && !useNames)}
              onclick={useChapters} title="Changes the book's chapters as ticked: their times, their names or both">Use Chapters</button>
    {:else}
      <button class="btn" disabled={!found || applying || loading || !missingToFill.length} onclick={() => apply(true)}
              title={missingToFill.length ? `Fills in only what the book has nothing for yet (${[...missingToFill].sort().join(', ')}). Details it already has, and its chapters, stay as they are.` : "The chosen books have nothing the book doesn't have already"}>Fill Missing Only</button>
      <button class="btn primary" disabled={!found || applying || loading} onclick={() => apply(false)} title="Replaces the book's details with the chosen ones">Use Chosen Details</button>
    {/if}
  </p>
  {#if helping}<HelpPanel navigator={helping} close={() => { helping = null; helpButton?.focus() }} over />{/if}
</dialog>

<style>
  .fetch { width: min(900px, calc(100vw - 32px)); }
  .query { display: flex; gap: 8px; margin-top: 12px; align-items: center; }
  .query .field { flex: 1; }

  .menu label { margin: 0; padding: 4px 0; }
  .menu input { accent-color: var(--accent); }
  .menu .link { justify-self: start; padding: 4px 0; }
  hr { border: 0; border-top: 1px solid var(--line); margin: 6px 0; width: 100%; }

  /* The list takes most of the width until a book is chosen, so long titles show whole. */
  .panes { display: grid; grid-template-columns: minmax(0, 520fr) minmax(0, 340fr); gap: 12px; height: min(430px, 58vh); margin-top: 12px; }
  .panes.chosen { grid-template-columns: minmax(0, 300fr) minmax(0, 560fr); }
  .results, .detail { min-height: 0; overflow: auto; }
  .results { border-radius: var(--r-m); background: var(--sunk); box-shadow: var(--sink); padding: 4px; }
  .detail { display: grid; gap: 10px; align-content: start; padding: 2px 6px 2px 2px; }

  .none { height: 100%; display: grid; place-content: center; justify-items: center; gap: 6px; padding: 16px; text-align: center; color: var(--muted); }
  .none :global(svg) { width: 34px; height: 34px; stroke-width: 1.3; }
  .none h3 { font-size: 15px; font-weight: 650; color: var(--text); }
  .none p { max-width: 30ch; }

  .results ul { display: grid; gap: 2px; }
  .results li { display: grid; grid-template-columns: auto minmax(0, 1fr); align-items: center; gap: 8px; padding: 4px 6px; border-radius: var(--r-s); }
  .results li:hover { background: color-mix(in oklch, var(--raised) 60%, transparent); }
  .results li.on { background: var(--accent-soft); }
  .results input { accent-color: var(--accent); margin: 0; }
  .pick { display: grid; grid-template-columns: 36px minmax(0, 1fr); gap: 8px; align-items: center; text-align: left; border-radius: 6px; padding: 2px 0; }
  .pick > span { display: grid; gap: 1px; min-width: 0; }
  .pick b { font-weight: 550; display: -webkit-box; -webkit-line-clamp: 2; line-clamp: 2; -webkit-box-orient: vertical; overflow: hidden; overflow-wrap: anywhere; }
  .pick .muted { white-space: nowrap; overflow: hidden; text-overflow: ellipsis; }
  .source { justify-self: start; font-size: 11px; font-weight: 550; color: var(--muted); padding: 0 5px; border: 1px solid var(--line); border-radius: 5px; }
  /* Where a picture is, or would be: an empty tile until it comes, and when there is none. */
  .thumb { width: 36px; height: 36px; border-radius: 4px; overflow: hidden; background: color-mix(in oklch, var(--line) 70%, transparent); }
  .thumb.large { width: 90px; height: 90px; border-radius: 6px; }
  .thumb img { display: block; width: 100%; height: 100%; object-fit: contain; background: var(--surface); }

  .fields { display: grid; grid-template-columns: max-content minmax(0, 1fr); gap: 8px 10px; align-items: baseline; }
  .fields > label { margin: 0; justify-self: end; font-size: 13px; }
  .value { display: grid; gap: 6px; min-width: 0; }
  .described { display: -webkit-box; -webkit-line-clamp: 4; line-clamp: 4; -webkit-box-orient: vertical; overflow: hidden; white-space: normal; }

  .bars { display: grid; grid-template-columns: minmax(0, 1fr) auto; gap: 12px; align-items: center; }
  .btn.compact { min-height: 28px; padding: 0 10px; font-size: 12.5px; }
  .switches { display: grid; gap: 2px; }
  .switches label { margin: 0; }
  .switches input { accent-color: var(--accent); }

  .loading { display: flex; align-items: center; gap: 8px; }
  .compare-pop { width: min(680px, calc(100vw - 32px)); padding: 20px; border: 0; border-radius: var(--r-l); background: var(--raised); color: var(--text); box-shadow: var(--raise-2); }

  .spinner { width: 14px; height: 14px; border-radius: 50%; border: 2px solid var(--line); border-top-color: var(--accent); animation: turn 0.8s linear infinite; flex: none; }
  .none .spinner { width: 22px; height: 22px; }
  @keyframes turn { to { rotate: 1turn; } }

  @media (max-width: 720px) {
    .panes, .panes.chosen { grid-template-columns: minmax(0, 1fr); height: auto; }
    .results { max-height: 36vh; }
    .detail { overflow: visible; }
    .bars { grid-template-columns: minmax(0, 1fr); }
  }
</style>
