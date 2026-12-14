<script lang="ts">
  // Add Files: from this computer, or from the folders the server was given (its sources).
  import { api, words } from '../lib/api'
  import { attempt } from '../lib/actions'
  import { size } from '../lib/format'
  import { page } from '../lib/page.svelte'
  import { choose, uploads } from '../lib/uploads.svelte'
  import { Navigator, topics } from '../lib/help.svelte'
  import HelpPanel from './HelpPanel.svelte'
  import Icon from './Icon.svelte'

  interface Source { index: number; name: string }
  interface Listing {
    path: string
    parent: string | null
    folders: { name: string; path: string }[]
    files: { name: string; path: string; bytes: number }[]
  }

  let { close }: { close: () => void } = $props()

  let sources = $state<Source[]>([])
  let source = $state(0)
  let listing = $state<Listing | null>(null)
  let problem = $state('')
  let picked = $state<string[]>([])
  // With one book selected, what is added can go into it instead of becoming books of its own.
  let intoSelected = $state(false)
  const into = $derived(intoSelected && page.one ? page.one.id : 'new')

  async function open(path: string) {
    try {
      listing = await api.get<Listing>(`/api/browse?${new URLSearchParams({ source: String(source), path })}`)
      picked = []
      problem = ''
    } catch (error) {
      problem = words(error)
    }
  }

  api.get<{ sources: Source[] }>('/api/sources').then((answer) => {
    sources = answer.sources
    source = sources[0]?.index ?? 0
    if (sources.length) open('')
  }, (error) => (problem = words(error)))

  async function fromHere(folder: boolean) {
    const files = await choose(folder)
    if (!files.length) return
    close()
    uploads.send(files, into)
  }

  async function add() {
    if (await attempt(() => api.post('/api/add', { source, paths: picked, into }))) close()
  }

  function modal(dialog: HTMLDialogElement) {
    dialog.showModal()
  }

  // Help beside the dialog: the dialog keeps the page busy, so help opens inside it.
  let helping = $state<Navigator | null>(null)
  let helpButton = $state<HTMLButtonElement>()
</script>

<dialog class="ask wide" use:modal onclose={close} aria-labelledby="add-title">
  <div class="ask-head">
    <h2 id="add-title">Add Files</h2>
    <button class="btn icon plain" bind:this={helpButton} aria-label="Help for Add Files" title="Help for Add Files" aria-pressed={!!helping} onclick={() => (helping = helping ? null : new Navigator(topics.addFiles))}><Icon name="help" /></button>
  </div>
  <p>Audio files, or folders of them. A folder becomes a book; you can also drop files anywhere on the page.</p>

  <h3>From this computer</h3>
  <div class="row from">
    <button class="btn" onclick={() => fromHere(false)}><Icon name="file" />Choose Files…</button>
    <button class="btn" onclick={() => fromHere(true)}><Icon name="books" />Choose a Folder…</button>
  </div>

  {#if sources.length}
    <h3>On the server</h3>
    {#if sources.length > 1}
      <select class="field" aria-label="Source folder" bind:value={source} onchange={() => open('')}>
        {#each sources as one (one.index)}<option value={one.index}>{one.name}</option>{/each}
      </select>
    {/if}
    {#if listing}
      <div class="row crumbs">
        <button class="btn icon plain" disabled={listing.parent === null} aria-label="Up one folder" title="Up one folder" onclick={() => open(listing?.parent ?? '')}><Icon name="back" /></button>
        <b>{listing.path || sources.find((one) => one.index === source)?.name}</b>
      </div>
      <ul class="well browse">
        {#each listing.folders as folder (folder.path)}
          <li>
            <input type="checkbox" value={folder.path} bind:group={picked} aria-label="Add the folder {folder.name}" />
            <button class="name" onclick={() => open(folder.path)} title="Open {folder.name}"><Icon name="books" />{folder.name}</button>
          </li>
        {/each}
        {#each listing.files as file (file.path)}
          <li>
            <label><input type="checkbox" value={file.path} bind:group={picked} /><span class="name"><Icon name="file" />{file.name}</span><span class="muted small">{size(file.bytes)}</span></label>
          </li>
        {:else}
          {#if !listing.folders.length}<li class="muted">No audio here.</li>{/if}
        {/each}
      </ul>
    {/if}
  {/if}
  <p class="said" role="alert">{problem}</p>

  {#if page.one}
    <label><input type="checkbox" class="switch" bind:checked={intoSelected} />Add to “{page.one.title || 'Untitled'}” instead of making new books</label>
  {/if}
  <p class="row">
    <button class="btn" onclick={close}>Cancel</button>
    {#if sources.length}<button class="btn primary" disabled={!picked.length} onclick={add}>Add {picked.length || ''} Selected</button>{/if}
  </p>
  {#if helping}<HelpPanel navigator={helping} close={() => { helping = null; helpButton?.focus() }} over />{/if}
</dialog>

<style>
  h3 { font-size: 13px; font-weight: 650; margin: 18px 0 8px; }
  .from, .crumbs { justify-content: flex-start; }
  .crumbs { margin-top: 8px; overflow-wrap: anywhere; }
  .browse { max-height: min(320px, 40dvh); overflow: auto; margin-top: 6px; padding: 6px; }
  .browse li, .browse label { display: flex; align-items: center; gap: 10px; margin: 0; }
  .browse li { padding: 5px 8px; border-radius: var(--r-s); }
  .browse li:hover { background: var(--raised); }
  .browse label { flex: 1; min-width: 0; cursor: pointer; }
  .name { display: flex; align-items: center; gap: 8px; flex: 1; min-width: 0; text-align: left; overflow: hidden; text-overflow: ellipsis; white-space: nowrap; }
  .said { min-height: 1.45em; font-size: 13px; color: var(--bad); }
</style>
