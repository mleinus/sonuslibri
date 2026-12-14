<script lang="ts">
  // A book's details, as the Mac app's panel has them. Each is saved when its field is left
  // or changed, and Undo takes it back.
  import { once } from '../lib/found'
  import { api } from '../lib/api'
  import { attempt } from '../lib/actions'
  import type { BookSummary, BookView } from '../lib/types'
  import Icon from './Icon.svelte'

  let { book, view }: { book: BookSummary; view: BookView } = $props()

  const meta = $derived(view.book.metadata)
  const common = ['en', 'es', 'fi', 'sv', 'no', 'da', 'de', 'fr', 'it', 'pt', 'nl', 'pl', 'ru', 'ja', 'zh']
  const named = new Intl.DisplayNames(navigator.language, { type: 'language' })
  const languages = $derived(meta.language && !common.includes(meta.language) ? [...common, meta.language] : common)
  const found = $derived(view.sources.map((from) => `${from.fields.map((field) => (field === 'Narrator' ? 'Read by' : field)).join(', ')} from ${from.source}`).join(' · '))

  const save = (change: Record<string, unknown>) => attempt(() => api.post(`/api/books/${book.id}/metadata`, change))
  const text = (key: string, clears = false) => (event: Event) => {
    const value = (event.currentTarget as HTMLInputElement | HTMLTextAreaElement | HTMLSelectElement).value.trim()
    save({ [key]: clears && !value ? null : value })
  }

  function year(event: Event) {
    const input = event.currentTarget as HTMLInputElement
    const value = Number(input.value)
    if (!input.value.trim()) save({ year: null })
    else if (Number.isInteger(value) && value >= 1 && value <= 9999) save({ year: value })
    else input.value = book.year?.toString() ?? ''
  }

  const genres = (list: string[]) => save({ genre: list.join(', ') })
  function genreKey(event: KeyboardEvent) {
    const input = event.currentTarget as HTMLInputElement
    const typed = input.value.replaceAll(',', '').trim()
    if ((event.key === 'Enter' || event.key === ',') && typed) {
      event.preventDefault()
      if (!book.genres.some((genre) => genre.toLowerCase() === typed.toLowerCase())) genres([...book.genres, typed])
      input.value = ''
    } else if (event.key === 'Backspace' && !input.value && book.genres.length) {
      genres(book.genres.slice(0, -1))
    }
  }
</script>

<dl>
  <dt><label for="d-title">Title</label></dt>
  <dd><input id="d-title" class="field" value={meta.title} placeholder="Untitled" onchange={text('title')} /></dd>
  <dt><label for="d-author">Author</label></dt>
  <dd><input id="d-author" class="field" value={meta.author} placeholder="No Author" onchange={text('author')} /></dd>
  <dt><label for="d-reader">Read by</label></dt>
  <dd><input id="d-reader" class="field" value={meta.narratedBy} placeholder="Narrator" onchange={text('narratedBy')} /></dd>
  <dt><label for="d-series">Series</label></dt>
  <dd class="row">
    <input id="d-series" class="field" value={meta.seriesName ?? ''} placeholder="None" onchange={text('seriesName', true)} />
    <input class="field short" value={meta.seriesNumber ?? ''} placeholder="#" aria-label="Number in the series" inputmode="decimal" onchange={text('seriesNumber', true)} />
    <span class="muted">of</span>
    <input class="field short" value={meta.seriesCount ?? ''} placeholder="#" aria-label="Books in the series" inputmode="numeric" onchange={text('seriesCount', true)} />
  </dd>
  <dt><label for="d-genre">Genres</label></dt>
  <dd>
    <div class="field tags">
      {#each once(book.genres) as genre (genre)}
        <span>{genre}<button aria-label="Remove {genre}" onclick={() => genres(once(book.genres).filter((one) => one !== genre))}><Icon name="close" /></button></span>
      {/each}
      <input id="d-genre" placeholder={book.genres.length ? '' : 'Add a genre'} onkeydown={genreKey} onblur={(event) => (event.currentTarget.value = '')} />
    </div>
  </dd>
  <dt><label for="d-year">Year</label></dt>
  <dd><input id="d-year" class="field" value={book.year ?? ''} placeholder="Year" inputmode="numeric" onchange={year} /></dd>
  <dt><label for="d-language">Language</label></dt>
  <dd>
    <select id="d-language" class="field" value={meta.language ?? ''} onchange={text('language', true)}>
      <option value="">Not Set</option>
      {#each languages as code (code)}<option value={code}>{named.of(code) ?? code}</option>{/each}
    </select>
  </dd>
  <dt><label for="d-edition">Edition</label></dt>
  <dd>
    <select id="d-edition" class="field" value={meta.edition ?? ''} onchange={text('edition', true)}>
      <option value="">Not Set</option>
      <option>Unabridged</option>
      <option>Abridged</option>
    </select>
  </dd>
</dl>
<textarea class="field" aria-label="Description" placeholder="Description" value={meta.description} onchange={text('description')}></textarea>
{#if found}<p class="small muted">{found}</p>{/if}
