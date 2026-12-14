<script lang="ts">
  // Check Library: what is wrong or left over in the library, and what to do about each.
  import { api } from '../lib/api'
  import { attempt, create } from '../lib/actions'
  import { app } from '../lib/app.svelte'
  import { cures, type Cure, type Finding } from '../lib/checkup'
  import { counted } from '../lib/format'
  import { fileName } from '../lib/making'
  import { page } from '../lib/page.svelte'
  import { route } from '../lib/route.svelte'
  import Icon from '../ui/Icon.svelte'

  let findings = $state<Finding[] | null>(null)
  let checking = $state(false)
  let sources = $state<{ index: number; name: string; path: string }[]>([])
  /// The finding whose files are being looked for, and where.
  let locating = $state<{ finding: Finding; source: number; path: string } | null>(null)

  const kinds = $derived([...new Set((findings ?? []).map((one) => one.kind))])
  const booksOf = (finding: Finding) => (app.state?.library.books ?? []).filter((book) => finding.books.includes(book.id))

  async function check() {
    checking = true
    const answer = await attempt(() => api.post<{ findings: Finding[] }>('/api/library/check'))
    checking = false
    if (answer) findings = answer.findings
  }
  check()
  api.get<{ sources: typeof sources }>('/api/sources').then((got) => (sources = got.sources), () => {})

  const fix = async <T,>(path: string, body: Record<string, unknown>, said: (answer: T) => string) => {
    const answer = await attempt(() => api.post<T>(`/api/library/check/${path}`, body))
    if (!answer) return
    page.say(said(answer))
    check()
  }
  const failed = (names: string[]) => (names.length ? ` ${counted(names.length, 'item')} couldn't be: ${names.slice(0, 3).join(', ')}${names.length > 3 ? '…' : ''}.` : '')

  const titles: Record<Cure, string> = { locate: 'Find the Files…', removeMissing: 'Remove from the Book', shrink: 'Make Smaller', trash: 'Delete…', updateDetails: 'Update Details', create: 'Create Again', showImport: 'Show the Import' }

  function cure(how: Cure, finding: Finding) {
    switch (how) {
      case 'locate':
        locating = { finding, source: sources[0]?.index ?? 0, path: '' }
        break
      case 'removeMissing':
        page.asking = {
          title: `Remove ${counted(finding.paths.length, 'missing file')} from “${finding.title}”?`, message: 'The book goes on without them. This can be undone.', button: 'Remove', danger: true,
          run: () => fix('remove-missing', { book: finding.books[0], paths: finding.paths }, () => 'The missing files were removed from the book.'),
        }
        break
      case 'shrink':
        fix<{ done: number; failed: string[]; limit: number }>('shrink', { paths: finding.paths }, (answer) => `${counted(answer.done, 'picture')} made ${answer.limit} points wide at most.${failed(answer.failed)}`)
        break
      case 'trash':
        page.asking = {
          title: `Delete ${counted(finding.paths.length, 'leftover')}?`, message: `${finding.paths.map(fileName).slice(0, 6).join('\n')}${finding.paths.length > 6 ? '\n…' : ''}\n\nNo book uses them. They can't be brought back from here.`, button: 'Delete', danger: true,
          run: () => fix<{ failed: string[] }>('trash', { paths: finding.paths }, (answer) => `Deleted.${failed(answer.failed)}`),
        }
        break
      case 'updateDetails':
        Promise.all(finding.books.map((id) => attempt(() => api.post(`/api/books/${id}/update-details`)))).then(check)
        break
      case 'create':
        create(booksOf(finding)).then(check)
        break
      case 'showImport':
        route.go('cd')
        break
    }
  }

  async function locate(event: SubmitEvent) {
    event.preventDefault()
    if (!locating) return
    const { finding, source, path } = locating
    locating = null
    fix<{ restored: number; failed: string[] }>('locate', { paths: finding.paths, source, path: path.trim() || undefined }, (answer) => `${counted(answer.restored, 'file')} found and put back.${failed(answer.failed)}`)
  }

  function modal(dialog: HTMLDialogElement) {
    dialog.showModal()
  }
</script>

<main class="main task" aria-label="Check Library">
  <div class="sub">
    <button class="btn icon plain" aria-label="Back to the library" title="Back to the library" onclick={() => route.go('')}><Icon name="back" /></button>
    <hgroup class="grow"><h1>Check Library</h1><p class="small muted">Missing files, half-imported discs, copies, audiobooks out of date, large pictures and leftovers</p></hgroup>
    <button class="btn" disabled={checking} onclick={check}>{checking ? 'Checking…' : 'Check Again'}</button>
  </div>
  <div class="body">
    {#if findings === null}
      <p class="muted" role="status">Checking the library…</p>
    {:else if !findings.length}
      <div class="empty"><h2>Nothing to fix</h2><p>Every book's files are where they should be, and nothing is left over.</p></div>
    {:else}
      {#each kinds as kind (kind)}
        {@const these = findings.filter((one) => one.kind === kind)}
        <h3>{these[0]!.kindTitle}</h3>
        <p class="muted small">{these[0]!.explanation}</p>
        <ul class="jobs">
          {#each these as finding (finding.id)}
            <li class="panel">
              <div>
                <b>{finding.title}</b>
                <p class="small muted">{finding.detail}</p>
                {#if finding.paths.length}
                  <details class="small muted"><summary>{counted(finding.paths.length, 'path')}</summary>{#each finding.paths as path, index (index)}<div class="path">{path}</div>{/each}</details>
                {/if}
              </div>
              <span class="row">
                {#if finding.books.length === 1 && booksOf(finding).length}<button class="btn" onclick={() => { page.only([finding.books[0]!]); route.go('') }}>Show the Book</button>{/if}
                {#each cures(finding) as how (how)}
                  <button class="btn" class:danger={how === 'trash' || how === 'removeMissing'} disabled={how === 'locate' && !sources.length} onclick={() => cure(how, finding)}>{titles[how]}</button>
                {/each}
              </span>
            </li>
          {/each}
        </ul>
      {/each}
    {/if}
  </div>
</main>

{#if locating}
  <dialog class="ask" use:modal onclose={() => (locating = null)} aria-labelledby="locate-title">
    <form onsubmit={locate}>
      <h2 id="locate-title">Where are the files of “{locating.finding.title}”?</h2>
      <p>The folder is searched for the missing files by name, and those found are put back in the book.</p>
      <label class="stack">Look in
        <select class="field" bind:value={locating.source}>{#each sources as source (source.index)}<option value={source.index}>{source.name}</option>{/each}</select>
      </label>
      <label class="stack">Folder in it (empty for all of it)<input class="field" bind:value={locating.path} placeholder="Author/Book" /></label>
      <p class="row"><button class="btn" type="button" onclick={() => (locating = null)}>Cancel</button><button class="btn primary">Look for Them</button></p>
    </form>
  </dialog>
{/if}

<style>
  .path { overflow-wrap: anywhere; padding: 2px 0; }
  .jobs .row { flex-wrap: wrap; justify-content: flex-end; }
</style>
