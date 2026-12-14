<script lang="ts">
  // What a book is made into: format, quality and how it is split; the files once made,
  // to download, and sending them to a home server.
  import { api } from '../lib/api'
  import { attempt } from '../lib/actions'
  import { chosen, fileName, makingChoices, type AudiobookOptions, type MakingChoices } from '../lib/making'
  import { page } from '../lib/page.svelte'
  import type { BookView } from '../lib/types'
  import Icon from './Icon.svelte'

  let { view }: { view: BookView } = $props()

  const book = $derived(view.book)
  const options = $derived(book.buildOptions)
  let choices = $state<MakingChoices | null>(null)
  let servers = $state<{ id: string; name: string }[]>([])
  makingChoices().then((got) => (choices = got), () => {})
  // Servers are set up in Settings, so they are asked for with each book shown.
  $effect(() => {
    void book.id
    api.get<{ servers: typeof servers }>('/api/send').then((got) => (servers = got.servers), () => {})
  })

  const style = $derived(choices?.partStyles.find((one) => one.id === options.partStyle))
  const custom = $derived(options.audio.preset === 'custom')
  const set = (change: Partial<AudiobookOptions>) => attempt(() => api.post(`/api/books/${book.id}/options`, change))
  const sound = (change: Partial<AudiobookOptions['audio']>) => set({ audio: { ...options.audio, ...change } })

  async function send(server: { id: string; name: string }) {
    if (await attempt(() => api.post('/api/send', { books: [book.id], server: server.id }))) page.say(`Sending “${book.metadata.title || 'Untitled'}” to ${server.name}.`)
  }
</script>

{#if choices}
  <div class="form">
    <label>Format
      <select class="field" value={options.format} onchange={(event) => set({ format: event.currentTarget.value as AudiobookOptions['format'] })}>
        <option value="m4b">Audiobook (.m4b)</option>
        <option value="m4a">Audio (.m4a)</option>
      </select>
    </label>
    <label>Quality
      <select class="field" value={options.audio.preset} onchange={(event) => { const choice = choices!.presets.find((one) => one.id === event.currentTarget.value); if (choice) set({ audio: chosen(options.audio, choice) }) }}>
        {#each choices.presets as preset (preset.id)}<option value={preset.id}>{preset.title}</option>{/each}
      </select>
    </label>
    {#if custom}
      <label>Kind
        <select class="field" value={options.audio.encoder} onchange={(event) => sound({ encoder: event.currentTarget.value as 'aac' | 'he-aac' })}>
          <option value="aac">AAC</option>
          <option value="he-aac">HE-AAC</option>
        </select>
      </label>
      <label>Bit rate (Kbps)<input class="field" type="number" min="8" max="512" value={Math.round(options.audio.dataRate / 1000)} onchange={(event) => sound({ dataRate: event.currentTarget.valueAsNumber * 1000 })} /></label>
      <label>Channels
        <select class="field" value={String(options.audio.channels)} onchange={(event) => sound({ channels: Number(event.currentTarget.value) })}>
          <option value="1">Mono</option>
          <option value="2">Stereo</option>
        </select>
      </label>
      <label>Sample rate
        <select class="field" value={String(options.audio.sampleRate)} onchange={(event) => sound({ sampleRate: Number(event.currentTarget.value) })}>
          {#each [22050, 24000, 32000, 44100, 48000] as rate (rate)}<option value={String(rate)}>{rate / 1000} kHz</option>{/each}
        </select>
      </label>
    {/if}
    <label>Files
      <select class="field" value={options.partStyle} onchange={(event) => set({ partStyle: event.currentTarget.value })}>
        {#each choices.partStyles as one (one.id)}<option value={one.id}>{one.title}</option>{/each}
      </select>
    </label>
    {#if style?.counted}
      <label>Parts<input class="field" type="number" min="1" max="999" value={options.partCount ?? 1} onchange={(event) => set({ partCount: event.currentTarget.valueAsNumber })} /></label>
    {/if}
    {#if style && (options.partCount ?? 1) > 1}<p class="small muted wide">{style.help}</p>{/if}
    <label class="wide switched">Even out the loudness<input type="checkbox" class="switch" checked={options.levelVolume ?? false} onchange={(event) => set({ levelVolume: event.currentTarget.checked })} /></label>
  </div>
{/if}

{#if book.builtFiles?.length}
  <ul class="made">
    {#each book.builtFiles as path, index (index)}
      <li><a class="link" href="/api/books/{book.id}/created/{index}" download={fileName(path)} title="Download {fileName(path)}"><Icon name="down" />{fileName(path)}</a></li>
    {/each}
  </ul>
  {#each servers as server (server.id)}
    <p><button class="btn" onclick={() => send(server)}><Icon name="send" />Send to {server.name}</button></p>
  {/each}
{/if}

<style>
  .form { display: grid; grid-template-columns: auto minmax(0, 1fr); gap: 8px 10px; align-items: center; }
  .form label { display: grid; grid-template-columns: subgrid; grid-column: 1 / -1; align-items: center; color: var(--muted); font-size: 12.5px; }
  .form .wide { grid-column: 1 / -1; }
  .form .switched { display: flex; justify-content: space-between; }
  .made { list-style: none; padding: 0; margin: 10px 0 0; display: grid; gap: 4px; }
  .made a { display: inline-flex; align-items: center; gap: 6px; white-space: normal; overflow-wrap: anywhere; }
</style>
