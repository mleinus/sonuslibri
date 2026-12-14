<script lang="ts">
  // The CD drives: which ones SonusLibri watches, their read offsets, and adding one by path.
  import { api, words } from '../lib/api'
  import type { Drive } from '../lib/types'
  import Icon from './Icon.svelte'

  let { drives = $bindable(), locked = null }: { drives: Drive[]; locked?: string | null } = $props()

  let problem = $state('')
  let note = $state('')
  let path = $state('')
  let busy = $state(false)

  async function ask(body: Record<string, unknown>, done = '') {
    problem = ''
    note = ''
    busy = true
    try {
      drives = (await api.post<{ drives: Drive[] }>('/api/setup/drives', body)).drives
      note = done
      return true
    } catch (error) {
      problem = words(error)
      return false
    } finally {
      busy = false
    }
  }

  async function add(event: SubmitEvent) {
    event.preventDefault()
    if (await ask({ add: path.trim() })) path = ''
  }

  const offset = (drive: Drive, value: number) => ask(Number.isFinite(value) ? { drive: drive.name, offset: value } : { drive: drive.name })
</script>

<ul class="found">
  {#each drives as drive (drive.device)}
    <li>
      <input type="checkbox" class="switch" checked={drive.on} disabled={!drive.canOpen} aria-label="Use {drive.name ?? drive.device}"
        onchange={(event) => ask({ device: drive.device, on: event.currentTarget.checked })} />
      <div>
        <b>{drive.name ?? drive.device}</b> <span class="muted small">{drive.device}</span>
        {#if drive.why}<p class="state bad small"><Icon name="alert" />{drive.why}</p>{/if}
        {#if drive.name}
          <label class="row small muted">Read offset
            <input class="field number" type="number" min="-5000" max="5000" value={drive.offset ?? ''} placeholder="not set" onchange={(event) => offset(drive, event.currentTarget.valueAsNumber)} />
            samples
          </label>
        {/if}
      </div>
      {#if drive.added}<button class="btn" onclick={() => ask({ remove: drive.device })}>Remove</button>{/if}
    </li>
  {:else}
    <li><span class="state warn"><Icon name="disc" /></span><div><b>No drive found</b><p class="muted small">SonusLibri then works with audio files only. A drive plugged in later shows up here.</p></div></li>
  {/each}
</ul>
<p class="row wrap">
  <button class="btn" disabled={busy || !drives.some((drive) => drive.name)} title="Ask the AccurateRip list for each drive's read offset" onclick={() => ask({ lookUp: true }, 'Looked up.')}>Look Up Read Offsets</button>
  {#if note}<span class="muted small" role="status">{note}</span>{/if}
</p>
<form class="row" onsubmit={add}>
  <input class="field" type="text" spellcheck="false" placeholder="/dev/sr1" aria-label="A drive's device path" bind:value={path} disabled={!!locked} />
  <button class="btn" disabled={busy || !!locked || !path.trim()}>Add a Drive</button>
</form>
{#if locked}<p class="state warn small"><Icon name="lock" />{locked}</p>{/if}
{#if problem}<p class="state bad small" role="alert">{problem}</p>{/if}
