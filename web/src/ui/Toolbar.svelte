<script lang="ts">
  import { api } from '../lib/api'
  import { attempt, create, findChapters } from '../lib/actions'
  import { app } from '../lib/app.svelte'
  import { drives as known } from '../lib/drives.svelte'
  import { help } from '../lib/help.svelte'
  import { page } from '../lib/page.svelte'
  import { hearingOf } from '../lib/review'
  import { route } from '../lib/route.svelte'
  import Icon from './Icon.svelte'
  import Services from './Services.svelte'

  let { toggle, add }: { toggle: (panel: 'side' | 'inspect') => void; add: () => void } = $props()

  const some = $derived(page.picked.length > 0)
  const disc = $derived(!!app.state?.discs.session)
  // A drive found by its disc counts too: the server lists only drives it was told to name.
  const drives = $derived(known.names.length > 0 || (app.state?.discs.drives.length ?? 0) > 0 || disc || (app.state?.rips.length ?? 0) > 0)
  $effect(() => {
    if (app.connected) known.read()
  })
  const ripping = $derived((app.state?.rips.length ?? 0) > 0)
  const rip = $derived(app.state?.rips[0])
  const activity = $derived(app.state?.activity)
  const canListen = $derived(app.state?.finding?.canListen ?? false)
  const heard = $derived(app.state?.finding?.hearing.find((one) => one.now))
  const creatable = $derived(page.picked.filter((book) => book.chapters > 0 && !book.queued && !book.creating))
</script>

<header class="bar">
  <div class="row">
    <button class="btn icon" aria-label="Sidebar" title="Sidebar" onclick={() => toggle('side')}><Icon name="sidebar" /></button>
    <button class="btn lead" title="Add audio files or folders as books" onclick={add}><Icon name="file" /><span class="label">Add Files</span></button>
    <button class="btn lead" title={disc ? 'Import the CD in the drive' : drives ? 'Shows the CD drive; there is no disc in it now' : 'No CD drive is switched on; shows how'} onclick={() => route.go('cd')}><Icon name="disc" /><span class="label">Import CD</span>{#if disc && !ripping}<span class="badge">1</span>{/if}</button>
    {#if drives}
      <button class="btn icon" disabled={!disc || ripping} aria-label="Eject" title={disc ? 'Eject the disc' : 'No disc in the drive'} onclick={() => attempt(() => api.post('/api/discs/eject'))}><Icon name="eject" /></button>
    {/if}
  </div>
  <span>
    {#if !app.connected}
      <span class="muted small" role="status">Connecting to the server…</span>
    {:else if rip}
      <span class="pill" role="status">
        <button class="words" title="Show the import" onclick={() => route.go('cd')}>{rip.title}{rip.timeLeft ? ` · ${rip.timeLeft}` : ''}</button>
        <progress value={rip.fraction} aria-label="How far the disc is"></progress>
      </span>
    {:else if activity}
      <span class="pill" role="status">
        <span class="words" title={activity.step}>{activity.title}{activity.step ? ` · ${activity.step}` : ''}</span>
        <progress value={activity.fraction} aria-label="How far it is"></progress>
        <button class="btn icon plain" aria-label="Stop" title="Stop" disabled={activity.canceled} onclick={() => attempt(() => api.post('/api/activity/stop'))}><Icon name="close" /></button>
      </span>
    {:else if heard}
      <span class="pill" role="status">
        <span class="words">{hearingOf(app.state?.finding, heard.book)} · {app.state?.library.books.find((book) => book.id === heard.book)?.title || 'Untitled'}</span>
        <progress value={heard.fraction} aria-label="How far the listening is"></progress>
        <button class="btn icon plain" aria-label="Stop listening" title="Stop listening" onclick={() => attempt(() => api.post('/api/listen/stop', { books: [heard.book] }))}><Icon name="close" /></button>
      </span>
    {:else if app.state?.status}
      <span class="muted small" role="status">{app.state.status.text}</span>
    {/if}
  </span>
  <div class="row right">
    <button class="btn" disabled={!some || !canListen} title={!canListen ? (app.state?.finding?.whyNot ?? "Chapters can't be found by listening on this server.") : some ? 'Find where each chapter begins by listening to the book' : 'Select a book first'} onclick={() => findChapters(page.picked)}>
      <Icon name="wave" /><span class="label">Find Chapters</span>
    </button>
    <button class="btn primary" disabled={!creatable.length} title={creatable.length ? 'Make the selected book into an audiobook' : 'Select a book with audio first'} onclick={() => create(creatable)}>
      <Icon name="books" /><span class="label">Create Audiobook</span>
    </button>
    <Services />
    <!-- While help shows in the panel's place, Details brings the book's details back. -->
    <button class="btn icon" aria-label="Details" title="Details" onclick={() => { if (help.shown) { help.shown = false; page.inspect = 'on' } else toggle('inspect') }}><Icon name="inspector" /></button>
    <button class="btn icon" aria-label="Help" title="Help for what the page shows (?)" aria-pressed={help.shown} onclick={() => help.toggle()}><Icon name="help" /></button>
    <label class="search"><Icon name="search" /><input type="search" placeholder="Search" aria-label="Search by title, author, reader or series" bind:value={page.search} /></label>
  </div>
</header>
