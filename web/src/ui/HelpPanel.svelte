<script lang="ts">
  // The user guide in the side panel: search, the way back and the guide's pages at the top,
  // the section below, with the rest of its page under it. Opened from a dialog (`over`), it
  // lies above the dimmed page beside the dialog.
  import { tick } from 'svelte'
  import { counted } from '../lib/format'
  import { guide, runs, type Hit } from '../lib/guide'
  import type { Navigator } from '../lib/help.svelte'
  import Icon from './Icon.svelte'

  let { navigator: nav, close, over = false }: { navigator: Navigator; close: () => void; over?: boolean } = $props()

  let element = $state<HTMLElement>()
  const section = $derived(guide.section(nav.topic))
  const page = $derived(section ? guide.pageOf(section) : undefined)
  const query = $derived(nav.query.trim())
  const hits = $derived<Hit[]>(query ? guide.search(query) : [])
  const others = $derived(page?.sections.filter((one) => one.id !== section?.id) ?? [])

  // A new section starts at its top, or at the heading a link pointed at.
  $effect(() => {
    const at = [nav.topic, nav.heading, nav.contents, query]
    tick().then(() => {
      if (!element || !at) return
      const heading = nav.heading ? element.querySelector(`[data-anchor="${CSS.escape(nav.heading)}"]`) : null
      if (heading) heading.scrollIntoView({ block: 'start' })
      else element.scrollTop = 0
    })
  })

  function keys(event: KeyboardEvent) {
    if (event.key !== 'Escape') return
    // In a dialog, Escape closes help first and the dialog only after.
    event.preventDefault()
    event.stopPropagation()
    if (nav.query) nav.query = ''
    else close()
  }

  /// The snippet with the searched word marked.
  function marked(snippet: string): { text: string; mark: boolean }[] {
    const word = query.split(/\s+/)[0]?.toLowerCase() ?? ''
    const at = word ? snippet.toLowerCase().indexOf(word) : -1
    if (at < 0) return [{ text: snippet, mark: false }]
    return [{ text: snippet.slice(0, at), mark: false }, { text: snippet.slice(at, at + word.length), mark: true }, { text: snippet.slice(at + word.length), mark: false }]
  }
</script>

{#snippet line(text: string)}{#each runs(text) as run, i (i)}{#if run.to}{@const to = run.to}<button class="link" class:strong={run.strong} onclick={() => nav.go(to)}>{run.text}</button>{:else if run.href}<a class="link" class:strong={run.strong} href={run.href} target="_blank" rel="noreferrer">{run.text}</a>{:else if run.code}<code>{run.text}</code>{:else if run.strong}<b>{run.text}</b>{:else if run.em}<i>{run.text}</i>{:else}{run.text}{/if}{/each}{/snippet}

<!-- svelte-ignore a11y_no_noninteractive_element_interactions -->
<aside class="inspect help" class:over aria-label="Help" bind:this={element} onkeydown={keys}>
  <div class="help-top">
    <div class="help-bar">
      <h2>Help</h2>
      <button class="btn icon plain" aria-label="Close help" title="Close help (Escape)" onclick={close}><Icon name="close" /></button>
    </div>
    <label class="search"><Icon name="search" /><input type="search" placeholder="Search help" aria-label="Search help" bind:value={nav.query} /></label>
    <div class="help-nav">
      <button class="btn plain icon" aria-label="Back" title="Back" disabled={!nav.canGoBack} onclick={() => nav.goBack()}><Icon name="back" /></button>
      <button class="btn plain page" aria-expanded={nav.contents} title="All pages of the guide" onclick={() => (nav.contents = !nav.contents)}>{page?.title ?? 'Contents'}<Icon name="down" /></button>
    </div>
  </div>

  {#if nav.contents}
    <nav class="toc" aria-label="All pages">
      {#each guide.pages as one (one.id)}
        <button aria-current={one.id === page?.id ? 'page' : undefined} onclick={() => nav.go(one.sections[0]?.id ?? one.id)}>
          {one.title}{#if one.sections.length > 1}<small>{counted(one.sections.length, 'section')}</small>{/if}
        </button>
      {/each}
    </nav>
  {:else if query}
    <div class="hits">
      <p class="small muted" role="status">{hits.length ? `${counted(hits.length, 'section')} ${hits.length === 1 ? 'mentions' : 'mention'} “${query}”` : `Nothing in the guide mentions “${query}”.`}</p>
      {#each hits as hit (hit.section.id)}
        <button onclick={() => nav.go(hit.section.id)}>
          <b>{hit.section.title}</b>
          <span>{guide.pageOf(hit.section)?.title} · {#each marked(hit.snippet) as part, i (i)}{#if part.mark}<mark>{part.text}</mark>{:else}{part.text}{/if}{/each}</span>
        </button>
      {/each}
    </div>
  {:else if section}
    <article>
      <h2>{section.title}</h2>
      {#each section.blocks as block, i (i)}
        {#if block.kind === 'heading'}
          <h3 data-anchor={block.anchor}>{block.text}</h3>
        {:else if block.kind === 'paragraph'}
          <p>{@render line(block.text)}</p>
        {:else if block.kind === 'list'}
          <svelte:element this={block.numbered ? 'ol' : 'ul'}>
            {#each block.items as item, n (n)}<li>{@render line(item)}</li>{/each}
          </svelte:element>
        {:else if block.kind === 'options'}
          <dl class="opts">
            {#each block.rows as row, n (n)}
              <div><dt>{@render line(row.name)}</dt>{#each row.about as said, m (m)}<dd>{@render line(said)}</dd>{/each}</div>
            {/each}
          </dl>
        {:else}
          <pre><code>{block.text}</code></pre>
        {/if}
      {/each}
    </article>
    {#if page && others.length}
      <section class="more">
        <h3>More in {page.title}</h3>
        <ul>{#each others as other (other.id)}<li><button class="link" onclick={() => nav.go(other.id)}>{other.title}</button></li>{/each}</ul>
      </section>
    {/if}
  {:else}
    <p class="muted">This part of the guide isn't in this copy.</p>
  {/if}
</aside>
