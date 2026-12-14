<script lang="ts">
  // One optional feature: what it is, its switch, and its own settings while it is on.
  import { api, words } from '../lib/api'
  import type { Plugin, ShelfFolder } from '../lib/settings'
  import Icon from './Icon.svelte'
  import SettingRow from './SettingRow.svelte'

  let { plugin, changed, said = null }: { plugin: Plugin; changed: () => Promise<unknown>; said?: string | null } = $props()

  // A service is taken out of Services: nothing more is sent there; its settings are kept.
  async function remove() {
    problem = ''
    try {
      await api.put(`/api/plugins/${plugin.id}/added`, { added: false })
    } catch (error) {
      problem = words(error)
    }
    await changed()
  }

  // A home server lists its library folders when its connection is checked.
  const checks = $derived(plugin.settings.some((setting) => setting.kind === 'library'))
  let libraries = $state<ShelfFolder[]>([])
  let checked = $state<{ ok: boolean; summary: string } | null>(null)
  let checking = $state(false)
  let problem = $state('')

  async function turn(on: boolean) {
    problem = ''
    try {
      await api.put(`/api/plugins/${plugin.id}/on`, { on })
    } catch (error) {
      problem = words(error)
    }
    await changed()
  }

  async function save(key: string, value: unknown) {
    await api.put(`/api/plugins/${plugin.id}/settings/${key}`, { value })
    await changed()
  }

  async function check() {
    checking = true
    try {
      const answer = await api.post<{ ok: boolean; summary: string; libraries: ShelfFolder[] }>(`/api/plugins/${plugin.id}/check`)
      checked = answer
      libraries = answer.libraries
    } catch (error) {
      checked = { ok: false, summary: words(error) }
    } finally {
      checking = false
    }
  }
</script>

<article class="plugin">
  <header>
    <div>
      <h3>{plugin.name}</h3>
      <p class="muted">{plugin.summary}</p>
    </div>
    <div class="row">
      {#if plugin.added}<button class="btn" onclick={remove} title="Stop sending to {plugin.name} and take it out of Services; its settings are kept">Remove Service</button>{/if}
      {#key plugin.on}
        <input type="checkbox" class="switch" checked={plugin.on} aria-label={plugin.added === undefined ? `Use ${plugin.name}` : `Send each new audiobook to ${plugin.name}`}
               onchange={(event) => turn(event.currentTarget.checked)} />
      {/key}
    </div>
  </header>
  {#if problem}<p class="state bad small" role="alert">{problem}</p>{/if}
  {#if plugin.on}
    {#each plugin.settings as setting (setting.key)}
      <SettingRow {setting} {libraries} {said} save={(value) => save(setting.key, value)} />
    {/each}
    {#if plugin.missing}<p class="state warn small"><Icon name="alert" />{plugin.missing}</p>{/if}
    {#if checks}
      <p class="row">
        <button class="btn" disabled={checking} onclick={check}>{checking ? 'Checking…' : 'Check Connection'}</button>
        {#if checked}<span class="state small {checked.ok ? 'good' : 'bad'}" role="status"><Icon name={checked.ok ? 'done' : 'alert'} />{checked.summary}</span>{/if}
      </p>
    {/if}
  {/if}
  {#if plugin.about}
    <details class="small muted">
      <summary>About this feature</summary>
      <p>{plugin.about}</p>
      <p>Version {plugin.version}{plugin.author ? `, by ${plugin.author}` : ''}</p>
    </details>
  {/if}
</article>
