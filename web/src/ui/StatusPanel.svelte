<script lang="ts">
  // The middle of the toolbar: what runs on the server, and beside it what else goes on.
  import { api } from '../lib/api'
  import { attempt } from '../lib/actions'
  import { app } from '../lib/app.svelte'
  import { closesAway } from '../lib/menu'
  import { shown, type Going } from '../lib/panel'
  import { hearingOf } from '../lib/review'
  import { route } from '../lib/route.svelte'
  import Icon from './Icon.svelte'

  const heard = $derived(app.state?.finding?.hearing.find((one) => one.now))
  const title = $derived(app.state?.library.books.find((book) => book.id === heard?.book)?.title || 'Untitled')
  const panel = $derived(shown({
    rips: app.state?.rips ?? [],
    activity: app.state?.activity ?? null,
    plugins: app.state?.plugins ?? [],
    heard: heard && { words: `${hearingOf(app.state?.finding, heard.book)} · ${title}`, fraction: heard.fraction, book: heard.book },
  }))
  const main = $derived(panel.main)

  /// How a thing is stopped here; a rip is stopped on its own page.
  const stops: Partial<Record<Going['kind'], (one: Going) => Promise<unknown>>> = {
    activity: () => api.post('/api/activity/stop'),
    heard: (one) => api.post('/api/listen/stop', { books: [one.book] }),
    plugin: (one) => api.post('/api/plugins/stop', { id: one.id }),
  }
  const line = (one: Going) => [one.title, one.step, one.timeLeft].filter(Boolean).join(' · ')
</script>

{#snippet stop(one: Going)}
  {@const act = stops[one.kind]}
  {#if act}
    <button class="btn icon plain" aria-label={one.kind === 'heard' ? 'Stop listening' : 'Stop'} title={one.kind === 'heard' ? 'Stop listening' : 'Stop'} disabled={one.stopping} onclick={() => attempt(() => act(one))}><Icon name="close" /></button>
  {/if}
{/snippet}

{#if !app.connected}
  <span class="muted small" role="status">Connecting to the server…</span>
{:else if main}
  <span class="pill" class:bare={!stops[main.kind] && !panel.aside.length} role="status">
    {#if main.kind === 'rip'}
      <button class="words" title="{main.about}. Shows the import" onclick={() => route.go('cd')}>{line(main)}</button>
    {:else}
      <span class="words" title={main.about}>{line(main)}</span>
    {/if}
    {#if main.kind !== 'plugin' || main.fraction !== undefined}<progress value={main.fraction} aria-label="How far it is"></progress>{/if}
    {#if panel.aside.length}
      <details class="menu aside" {@attach closesAway}>
        <summary class="btn icon plain" aria-label="Also going on: {panel.aside.map(line).join('; ')}" title={panel.aside.map(line).join('\n')}>
          {#each new Set(panel.aside.map((one) => one.icon)) as icon (icon)}<Icon name={icon} />{/each}
        </summary>
        <div class="panel">
          {#each panel.aside as one, index (index)}
            <div class="one">
              <Icon name={one.icon} />
              <div>
                <b>{one.title}</b>
                {#if one.kind === 'rip'}<span class="small">{one.about}</span>{/if}
                <span class="muted small">{[one.step, one.timeLeft].filter(Boolean).join(' · ')}</span>
                {#if one.fraction !== undefined}<progress value={one.fraction} aria-label="How far it is"></progress>{/if}
              </div>
              {@render stop(one)}
            </div>
          {/each}
        </div>
      </details>
    {/if}
    {@render stop(main)}
  </span>
{:else if app.state?.status}
  <span class="muted small" role="status">{app.state.status.text}</span>
{/if}
