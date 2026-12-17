<script lang="ts">
  import { app } from '../lib/app.svelte'
  import { counts, type Filter } from '../lib/books'
  import { underWay } from '../lib/making'
  import { page } from '../lib/page.svelte'
  import { route } from '../lib/route.svelte'
  import Icon from './Icon.svelte'
  import Update from './Update.svelte'

  let { element = $bindable() }: { element?: HTMLElement } = $props()

  const count = $derived(counts(page.books))
  const settings = $derived(route.parts[0] === 'settings')
  // Choosing a list while another view shows goes back to the books.
  function show(filter: Filter) {
    page.filter = filter
    if (route.parts[0]) route.go('')
  }
  const lists: { title: string; items: [Filter, string, string][] }[] = [
    { title: 'Library', items: [['all', 'All Books', 'books'], ['session', 'Added This Session', 'plus'], ['audiobooks', 'Audiobooks', 'headphones']] },
    { title: 'To Do', items: [['toReview', 'To Review', 'wave'], ['notCreated', 'Not Created Yet', 'circle'], ['noChapters', 'No Chapters Yet', 'list'], ['missingBasics', 'Missing Basics', 'alert'], ['incompleteDetails', 'Missing Details', 'half']] },
  ]
</script>

<nav class="side" aria-label="Lists" bind:this={element}>
  {#each lists as list (list.title)}
    <h3>{list.title}</h3>
    <ul>
      {#each list.items as [filter, name, glyph] (filter)}
        <li>
          <button aria-current={page.filter === filter && !route.parts[0] ? 'page' : undefined} onclick={() => show(filter)}>
            <Icon name={glyph} />{name}<small>{count[filter] || ''}</small>
          </button>
        </li>
      {/each}
    </ul>
  {/each}
  <div class="foot">
    <Update />
    <ul>
      <li><button aria-current={route.parts[0] === 'queue' ? 'page' : undefined} onclick={() => route.go(route.parts[0] === 'queue' ? '' : 'queue')}><Icon name="list" />Queue<small>{underWay(app.state) || ''}</small></button></li>
      <li><button aria-current={route.parts[0] === 'check' ? 'page' : undefined} onclick={() => route.go(route.parts[0] === 'check' ? '' : 'check')}><Icon name="done" />Check Library</button></li>
      <li><button aria-current={settings ? 'page' : undefined} onclick={() => route.go(settings ? '' : 'settings')}><Icon name="gear" />Settings</button></li>
      {#if app.about?.access === 'password'}<li><button onclick={() => app.signOut()}><Icon name="lock" />Sign Out</button></li>{/if}
    </ul>
  </div>
</nav>

<style>
  .foot { margin-top: auto; }
  .foot ul { margin-top: 4px; padding-top: 8px; border-top: 1px solid var(--line); }
</style>
