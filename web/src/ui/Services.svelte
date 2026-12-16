<script lang="ts">
  // The services set up in Settings as small icons: the colour says how each is doing, and the
  // rest is under it. The shape changes with the colour, for eyes that don't tell them apart.
  import { api } from '../lib/api'
  import { app } from '../lib/app.svelte'
  import { closesAway } from '../lib/menu'
  import { route } from '../lib/route.svelte'
  import { drawn, said } from '../lib/services'
  import type { ServiceStatus } from '../lib/types'
  import Icon from './Icon.svelte'

  let checking = $state(false)

  async function check() {
    checking = true
    try {
      await api.post('/api/services/check')
    } catch {
      // The server itself is gone: the page says that in the toolbar's middle.
    } finally {
      checking = false
    }
  }
  // A page just opened, or back after the server was away, looks again.
  $effect(() => {
    if (app.connected) check()
  })

  function settings(event: MouseEvent, page: string) {
    const menu = (event.currentTarget as HTMLElement).closest('details')
    if (menu) menu.open = false
    route.go(page)
  }
  const tone = (service: ServiceStatus) => ({ up: 'good', trouble: 'bad', away: '', checking: '' })[service.standing]
</script>

{#each app.state?.services ?? [] as service (service.id)}
  {@const look = drawn(service)}
  <details class="menu service" data-standing={service.standing} {@attach closesAway}>
    <summary class="btn icon plain" aria-label="{service.name}: {said(service)}" title="{service.name}: {said(service)}">
      <Icon name={look.icon} />
      {#if service.standing === 'trouble'}<span class="mark" aria-hidden="true">!</span>{/if}
    </summary>
    <div class="panel">
      <b>{service.name}</b>
      <span class="state {tone(service)}" role="status">{said(service)}</span>
      {#if service.detail}<span class="muted small">{service.detail}.</span>{/if}
      <div class="row">
        {#if look.checked}<button type="button" class="link small" disabled={checking} onclick={check}>{checking ? 'Checking…' : 'Check Now'}</button>{/if}
        <button type="button" class="link small" onclick={(event) => settings(event, look.settings)}>Settings…</button>
      </div>
    </div>
  </details>
{/each}
