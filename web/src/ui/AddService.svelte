<script lang="ts">
  // The services not added yet: one chosen here shows in Services, switched on.
  import { api, words } from '../lib/api'
  import { closesAway } from '../lib/menu'
  import type { Plugin } from '../lib/settings'
  import Icon from './Icon.svelte'

  let { services, changed, start = false }: { services: Plugin[]; changed: () => Promise<unknown>; start?: boolean } = $props()
  let menu = $state<HTMLDetailsElement>()
  let problem = $state('')

  async function add(service: Plugin) {
    problem = ''
    if (menu) menu.open = false
    try {
      await api.put(`/api/plugins/${service.id}/added`, { added: true })
    } catch (error) {
      problem = words(error)
    }
    await changed()
  }
</script>

<details class="menu" class:start bind:this={menu} {@attach closesAway}>
  <summary class="btn"><Icon name="plus" />Add Service<Icon name="down" /></summary>
  <div class="panel">
    {#each services as service (service.id)}
      <button type="button" class="item" onclick={() => add(service)}>{service.name}</button>
    {/each}
  </div>
</details>
{#if problem}<p class="state bad small" role="alert">{problem}</p>{/if}
