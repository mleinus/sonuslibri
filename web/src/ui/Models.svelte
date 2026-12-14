<script lang="ts">
  // The speech models that hear chapter headings: which are here, and fetching or removing one.
  import { api, words } from '../lib/api'
  import { size } from '../lib/format'

  interface Model {
    file: string
    name: string
    megabytes: number
    about: string
    known: boolean
    installed: boolean
    downloading: boolean
    progress: number | null
    error: string | null
  }

  let models = $state<Model[]>([])
  let folder = $state('')
  let problem = $state('')
  let timer: ReturnType<typeof setTimeout> | undefined

  async function load() {
    clearTimeout(timer)
    try {
      const answer = await api.get<{ folder: string; models: Model[] }>('/api/speech/models')
      models = answer.models
      folder = answer.folder
      // The server sends no events for a download: ask again while one runs.
      if (models.some((model) => model.downloading)) timer = setTimeout(load, 1000)
    } catch (error) {
      problem = words(error)
    }
  }

  $effect(() => {
    load()
    return () => clearTimeout(timer)
  })

  async function ask(work: Promise<unknown>) {
    problem = ''
    try {
      await work
    } catch (error) {
      problem = words(error)
    }
    await load()
  }

  const at = (model: Model) => `/api/speech/models/${encodeURIComponent(model.file)}`
</script>

<ul class="found">
  {#each models as model (model.file)}
    <li>
      <div>
        <b>{model.name}</b> <span class="muted small">{size(model.megabytes * 1_000_000)}</span>
        <p class="muted small">{model.about}</p>
        {#if model.downloading}<progress value={model.progress ?? undefined} aria-label="Fetched so far"></progress>{/if}
        {#if model.error}<p class="state bad small" role="alert">{model.error}</p>{/if}
      </div>
      {#if model.downloading}
        <button class="btn" onclick={() => ask(api.post(`${at(model)}/cancel`))}>Stop</button>
      {:else if model.installed}
        <button class="btn" onclick={() => ask(api.del(at(model)))}>Remove</button>
      {:else if model.known}
        <button class="btn" onclick={() => ask(api.post(`${at(model)}/download`))}>Download</button>
      {/if}
    </li>
  {/each}
</ul>
{#if folder}<p class="muted small path">Kept in {folder}</p>{/if}
{#if problem}<p class="state bad small" role="alert">{problem}</p>{/if}
