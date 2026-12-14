<script lang="ts">
  // Where SonusLibri keeps things: each folder, whether it can be written, and for the ones
  // not fixed when the program was started, a place to choose another.
  import { api, words } from '../lib/api'
  import type { Folder } from '../lib/types'
  import Icon from './Icon.svelte'

  let { folders = $bindable(), account, locked = null }: { folders: Folder[]; account: string; locked?: string | null } = $props()

  let problem = $state('')
  let version = $state(0)

  async function ask(body: Record<string, string>) {
    problem = ''
    try {
      folders = (await api.post<{ folders: Folder[] }>('/api/setup/folders', body)).folders
    } catch (error) {
      problem = words(error)
      version += 1
    }
  }

  const fine = (folder: Folder) => folder.canWrite || !folder.mustWrite
  const chosen = (folder: Folder) => !folder.fixed && ['audiobooks', 'music'].includes(folder.id)
</script>

<ul class="found">
  {#each folders as folder (folder.id)}
    <li>
      <span class="state {fine(folder) ? 'good' : 'bad'}"><Icon name={fine(folder) ? 'done' : 'alert'} /></span>
      <div>
        <b>{folder.label}</b>
        {#if !chosen(folder)}
          <p class="muted small path">{folder.path}</p>
        {:else}
          {#key version}
            <input class="field" type="text" spellcheck="false" value={folder.path} aria-label="{folder.label} folder" disabled={!!locked} onchange={(event) => ask({ [folder.id]: event.currentTarget.value.trim() })} />
          {/key}
        {/if}
        {#if folder.why}<p class="state {fine(folder) ? 'warn' : 'bad'} small">{folder.why}</p>{/if}
      </div>
    </li>
  {/each}
</ul>
<p class="row wrap">
  <button class="btn" onclick={() => ask({})}>Check Again</button>
  <span class="muted small">SonusLibri runs as {account}.</span>
</p>
{#if locked && folders.some(chosen)}<p class="state warn small"><Icon name="lock" />{locked}</p>{/if}
{#if problem}<p class="state bad small" role="alert">{problem}</p>{/if}
