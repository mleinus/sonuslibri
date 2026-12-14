<script lang="ts">
  // The programs SonusLibri runs: found or not, and for setup a place to say where one is.
  import { api, words } from '../lib/api'
  import type { Tool } from '../lib/types'
  import Icon from './Icon.svelte'

  let { tools, locked = null, edit = false, changed }: {
    tools: Tool[]
    /// Why paths can't be given now; null when they can.
    locked?: string | null
    edit?: boolean
    changed?: () => Promise<unknown>
  } = $props()

  let problem = $state('')

  async function place(tool: Tool, path: string) {
    problem = ''
    try {
      await api.post('/api/setup/tools', { [tool.name]: path.trim() })
      await changed?.()
    } catch (error) {
      problem = words(error)
    }
  }
</script>

<ul class="found">
  {#each tools as tool (tool.name)}
    <li>
      <span class="state {tool.path ? 'good' : tool.needed ? 'bad' : 'warn'}"><Icon name={tool.path ? 'done' : 'alert'} /></span>
      <div>
        <b>{tool.name}</b>
        {#if tool.path}
          <span class="muted">{tool.version ?? 'found'}</span>
          <p class="muted small path">{tool.path}</p>
        {:else}
          <span class="muted">not found</span>
          <p class="muted small">{tool.needed ? 'Needed' : 'Optional'}: {tool.for}</p>
        {/if}
        {#if edit && !tool.path}
          <input class="field" type="text" spellcheck="false" placeholder="/usr/bin/{tool.name}" aria-label="Where {tool.name} is" disabled={!!locked}
            onchange={(event) => place(tool, event.currentTarget.value)} />
        {/if}
      </div>
    </li>
  {/each}
</ul>
{#if edit && locked && tools.some((tool) => !tool.path)}<p class="state warn small"><Icon name="lock" />{locked}</p>{/if}
{#if problem}<p class="state bad small" role="alert">{problem}</p>{/if}
