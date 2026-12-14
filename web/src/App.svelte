<script lang="ts">
  import { tick, untrack } from 'svelte'
  import { app } from './lib/app.svelte'
  import { help } from './lib/help.svelte'
  import sprite from './lib/icons.svg?raw'
  import { page } from './lib/page.svelte'
  import { route } from './lib/route.svelte'
  import { dropped, uploads } from './lib/uploads.svelte'
  import AddFiles from './ui/AddFiles.svelte'
  import Asks from './ui/Asks.svelte'
  import FindInfo from './ui/FindInfo.svelte'
  import HelpPanel from './ui/HelpPanel.svelte'
  import Inspector from './ui/Inspector.svelte'
  import Player from './ui/Player.svelte'
  import Sidebar from './ui/Sidebar.svelte'
  import Toast from './ui/Toast.svelte'
  import Toolbar from './ui/Toolbar.svelte'
  import Book from './views/Book.svelte'
  import Check from './views/Check.svelte'
  import Disc from './views/Disc.svelte'
  import Library from './views/Library.svelte'
  import Queue from './views/Queue.svelte'
  import Review from './views/Review.svelte'
  import Settings from './views/Settings.svelte'
  import Setup from './views/Setup.svelte'
  import SignIn from './views/SignIn.svelte'

  app.start()

  let adding = $state(false)
  // Files dragged over the page: anywhere on it adds them, as on the Mac app's window.
  let dropping = $state(false)
  const files = (event: DragEvent) => app.stage === 'library' && !!event.dataTransfer?.types.includes('Files')

  function over(event: DragEvent) {
    if (!files(event)) return
    event.preventDefault()
    dropping = true
  }

  async function drop(event: DragEvent) {
    if (!files(event) || !event.dataTransfer) return
    event.preventDefault()
    dropping = false
    uploads.send(await dropped(event.dataTransfer), 'new')
  }

  // ? shows or hides help, unless it is typed into a field or a dialog is open.
  function keys(event: KeyboardEvent) {
    if (event.key !== '?' || event.metaKey || event.ctrlKey || event.altKey || app.stage !== 'library') return
    if ((event.target as HTMLElement).closest('input, textarea, select, [contenteditable], dialog')) return
    event.preventDefault()
    help.toggle()
  }

  // Help open follows the page to what it shows.
  $effect(() => {
    const topic = help.context
    if (untrack(() => help.shown)) untrack(() => help.navigator.go(topic))
  })

  // Closed from inside, help hands the keyboard back to its toolbar button.
  function closeHelp() {
    help.shown = false
    tick().then(() => document.querySelector<HTMLElement>('.bar [aria-label="Help"]')?.focus())
  }

  const panels = $state<{ side?: HTMLElement; inspect?: HTMLElement }>({})
  // A panel's button closes it when it shows and opens it when it doesn't, whichever way
  // the window's width had it.
  const toggle = (panel: 'side' | 'inspect') => (page[panel] = panels[panel]?.offsetWidth ? 'off' : 'on')
</script>

<svelte:window onkeydown={keys} ondragover={over} ondragleave={(event) => { if (!event.relatedTarget) dropping = false }} ondrop={drop} />

<!-- The icons are the page's own file, drawn once and used by name. -->
{@html sprite}

{#if app.stage === 'starting'}
  <main class="waiting">
    {#if app.problem}
      <p role="alert">{app.problem}</p>
      <button class="btn" onclick={() => app.start()}>Try Again</button>
    {/if}
  </main>
{:else if app.stage === 'signIn'}
  <SignIn />
{:else if app.stage === 'setup'}
  <Setup />
{:else}
  <div class="app" data-side={page.side} data-inspect={page.inspect}>
    <Toolbar {toggle} add={() => (adding = true)} />
    <Sidebar bind:element={panels.side} />
    {#if route.parts[0] === 'settings'}
      <Settings />
      {#if help.shown}<HelpPanel navigator={help.navigator} close={closeHelp} />{/if}
    {:else}
      {#if route.parts[0] === 'book' && route.parts[1]}
        {#key route.parts[1]}<Book id={route.parts[1]} />{/key}
      {:else if route.parts[0] === 'review' && route.parts[1]}
        {#key route.parts[1]}<Review id={route.parts[1]} />{/key}
      {:else if route.parts[0] === 'check'}
        <Check />
      {:else if route.parts[0] === 'queue'}
        <Queue />
      {:else if route.parts[0] === 'cd'}
        <Disc />
      {:else}
        <Library add={() => (adding = true)} />
      {/if}
      {#if help.shown}<HelpPanel navigator={help.navigator} close={closeHelp} />{:else}<Inspector bind:element={panels.inspect} />{/if}
    {/if}
    <Player />
    {#if page.lookingUp}{#key page.lookingUp.id}<FindInfo book={page.lookingUp} chaptersOnly={page.chaptersOnly} />{/key}{/if}
  </div>
  <Toast />
  <Asks />
  {#if adding}<AddFiles close={() => (adding = false)} />{/if}
  {#if dropping}<div class="drop">Drop to add to the library</div>{/if}
{/if}

<style>
  .waiting { min-height: 100dvh; display: grid; place-content: center; justify-items: center; gap: 12px; }
</style>
