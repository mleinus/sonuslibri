<script lang="ts">
  // A book's outline: its chapters and the files they are made of, to name, order, join,
  // split and listen to.
  import { SvelteSet } from 'svelte/reactivity'
  import { api } from '../lib/api'
  import { attempt, choosePicture } from '../lib/actions'
  import { app } from '../lib/app.svelte'
  import { extend } from '../lib/books'
  import { clock, counted } from '../lib/format'
  import { nudge, outline, startOf } from '../lib/outline'
  import { page } from '../lib/page.svelte'
  import { player } from '../lib/player.svelte'
  import { route } from '../lib/route.svelte'
  import type { Chapter } from '../lib/types'
  import Icon from '../ui/Icon.svelte'

  let { id }: { id: string } = $props()
  /// The book as the library lists it, for Fetch Chapters.
  const summary = $derived(app.state?.library.books.find((one) => one.id === id))

  // The book panel beside the outline is about this book.
  $effect(() => {
    app.want(id)
    page.only([id])
  })

  const view = $derived(app.books.get(id))
  const book = $derived(view?.book)
  const rows = $derived(book ? outline(book) : [])
  const gone = $derived(!!app.state && !app.state.library.books.some((one) => one.id === id))

  /// What is selected: chapters and files, by id.
  const picked = new SvelteSet<string>()
  /// The chapters shown with their files.
  const open = new SvelteSet<string>()
  let anchor: string | null = null
  let renumbering = $state(false)
  let pattern = $state({ format: 'Chapter {number}', startNumber: 1, padNumbers: false, digits: 2 })
  let dragged: string[] = []
  let over = $state<string | null>(null)

  const chapterIDs = $derived(rows.map((row) => row.chapter.id))
  /// Every row in the order it is shown, for Shift and the arrow keys.
  const shown = $derived(rows.flatMap((row) => [row.chapter.id, ...(open.has(row.chapter.id) ? row.chapter.files.map((file) => file.id) : [])]))
  const chapters = $derived(rows.filter((row) => picked.has(row.chapter.id)).map((row) => row.chapter))
  const files = $derived(rows.flatMap((row) => row.chapter.files).filter((file) => picked.has(file.id)))
  const one = $derived(chapters.length === 1 && !files.length ? chapters[0] : undefined)
  const selection = $derived([...chapters.map((chapter) => chapter.id), ...files.map((file) => file.id)])
  const hearing = $derived(player.bookID === id ? player.chapter?.chapter.id : undefined)

  const post = (path: string, body: Record<string, unknown> = {}) => attempt(() => api.post(`/api/books/${id}/${path}`, body))

  function pick(row: string, event: MouseEvent | KeyboardEvent) {
    if (event.shiftKey && anchor) {
      picked.clear()
      for (const each of extend(shown, anchor, row)) picked.add(each)
      return
    }
    if (event.metaKey || event.ctrlKey) {
      if (!picked.delete(row)) picked.add(row)
    } else {
      picked.clear()
      picked.add(row)
    }
    anchor = row
  }

  async function remove() {
    if (!selection.length) return
    const what = selection.length === 1 ? `“${one?.name ?? files[0]?.name ?? 'it'}”` : `${selection.length} items`
    if (await post('chapters/remove', { selection })) {
      picked.clear()
      page.say(`Removed ${what} from the book.`, true)
    }
  }

  async function split() {
    const made = await attempt(() => api.post<{ book: string }>('/api/books', { book: id, selection }))
    if (!made) return
    page.say('The selection is a book of its own now.', true)
    route.go(`book/${made.book}`)
  }

  const move = (by: -1 | 1) => {
    const at = nudge(chapterIDs, new Set(chapters.map((chapter) => chapter.id)), by)
    if (at !== null) post('chapters/move', { ids: chapters.map((chapter) => chapter.id), toBook: id, at })
  }

  async function picture(chapter: Chapter) {
    const chosen = await choosePicture()
    if (chosen) attempt(() => api.put(`/api/chapters/${chapter.id}/picture`, chosen))
  }

  function keys(event: KeyboardEvent) {
    const target = event.target as HTMLElement
    if (target.closest('input, textarea, select, dialog')) return
    if (event.altKey && (event.key === 'ArrowUp' || event.key === 'ArrowDown') && chapters.length) {
      event.preventDefault()
      move(event.key === 'ArrowUp' ? -1 : 1)
    } else if (event.key === 'ArrowUp' || event.key === 'ArrowDown') {
      const from = anchor ? shown.indexOf(anchor) : -1
      const to = shown[Math.min(Math.max(0, from + (event.key === 'ArrowUp' ? -1 : 1)), shown.length - 1)]
      if (!to) return
      event.preventDefault()
      if (event.shiftKey && anchor) picked.add(to)
      else pick(to, event)
      anchor = to
      document.querySelector<HTMLElement>(`[data-row="${to}"]`)?.focus()
    } else if (event.key === 'Delete' || event.key === 'Backspace') {
      event.preventDefault()
      remove()
    } else if (event.key === 'Escape') {
      picked.clear()
    } else if (event.key === ' ' && one) {
      event.preventDefault()
      player.play(id, startOf(book!, one.id))
    }
  }

  // Dragging: chapters to another place in the book, files into another chapter.
  function drag(event: DragEvent, row: string) {
    dragged = picked.has(row) ? selection : [row]
    event.dataTransfer?.setData('text/plain', row)
    if (event.dataTransfer) event.dataTransfer.effectAllowed = 'move'
  }

  function drop(event: DragEvent, chapter: Chapter) {
    event.preventDefault()
    event.stopPropagation()
    over = null
    const moving = dragged
    dragged = []
    const movedChapters = moving.filter((each) => chapterIDs.includes(each))
    if (movedChapters.length) {
      // Dropped on a row's lower half, they go after it.
      const box = (event.currentTarget as HTMLElement).getBoundingClientRect()
      const after = event.clientY > box.top + box.height / 2
      post('chapters/move', { ids: movedChapters, toBook: id, at: chapterIDs.indexOf(chapter.id) + (after ? 1 : 0) })
    } else if (moving.length) {
      post('files/move', { ids: moving, toChapter: chapter.id })
    }
  }

  async function renumber(event: SubmitEvent) {
    event.preventDefault()
    if (await post('chapters/renumber', { selection: chapters.map((chapter) => chapter.id), ...pattern })) renumbering = false
  }

  function modal(dialog: HTMLDialogElement) {
    dialog.showModal()
  }
</script>

<svelte:window onkeydown={keys} />

<main class="main book" aria-label="Chapters">
  <div class="sub">
    <button class="btn icon plain" aria-label="Back to the library" title="Back to the library" onclick={() => route.go('')}><Icon name="back" /></button>
    <hgroup class="grow">
      <h1>{book?.metadata.title || 'Untitled'}</h1>
      {#if view}<p class="small muted">{book?.metadata.author || 'No Author'} · {counted(rows.length, 'chapter')}, {clock(view.seconds)}</p>{/if}
    </hgroup>
    <button class="btn icon plain" disabled={!app.state?.canUndo} aria-label="Undo" title="Undo" onclick={() => attempt(() => api.post('/api/undo'))}><Icon name="undo" /></button>
    <button class="btn icon plain" disabled={!app.state?.canRedo} aria-label="Redo" title="Redo" onclick={() => attempt(() => api.post('/api/redo'))}><Icon name="redo" /></button>
  </div>
  <div class="sub tools" role="toolbar" aria-label="Chapters">
    <button class="btn" disabled={chapters.length < 2} title="Make the selected chapters one" onclick={() => post('chapters/join', { selection })}>Join</button>
    <button class="btn" disabled={!chapters.some((chapter) => chapter.files.length > 1)} title="Make each file of the selected chapter a chapter" onclick={() => post('chapters/split', { selection })}>Split</button>
    <button class="btn" disabled={!files.length} title="Make the selected files a chapter of their own" onclick={() => post('files/new-chapter', { ids: files.map((file) => file.id) })}>New Chapter from Files</button>
    <button class="btn" disabled={!selection.length || selection.length === rows.length + files.length} title="Take the selected chapters and files out into a book of their own" onclick={split}>New Book from Selection</button>
    <button class="btn" disabled={player.bookID !== id} title={player.bookID === id ? `Begin a chapter at ${clock(player.at)}, where the sound is` : 'Play the book to the place first'}
      onclick={() => post('chapters/add', { name: 'New Chapter', at: player.at })}><Icon name="bookmark" />Add Chapter Here</button>
    <button class="btn" disabled={!rows.length} onclick={() => (renumbering = true)}>Rename…</button>
    <button class="btn" disabled={!rows.length || !summary} title="Look the book up in the catalogues with chapter lists (AudioSilo, Audible) and see their chapters beside yours"
            onclick={() => summary && page.lookUp(summary, true)}>Fetch Chapters…</button>
    <span class="grow"></span>
    {#if one}
      <button class="btn" onclick={() => picture(one)}><Icon name="image" />{one.artName ? 'Change Picture' : 'Picture…'}</button>
      {#if one.artName}<button class="btn" onclick={() => attempt(() => api.del(`/api/chapters/${one.id}/picture`))}>Remove Picture</button>{/if}
    {/if}
    <button class="btn icon" disabled={!chapters.length} aria-label="Move up" title="Move up (Alt ↑)" onclick={() => move(-1)}><Icon name="down" /></button>
    <button class="btn icon" disabled={!chapters.length} aria-label="Move down" title="Move down (Alt ↓)" onclick={() => move(1)}><Icon name="down" /></button>
    <button class="btn danger" disabled={!selection.length} onclick={remove}>Remove</button>
  </div>
  <div class="body">
    {#if gone}
      <div class="empty"><p>This book is no longer in the library.</p><p><button class="btn" onclick={() => route.go('')}>Back to the Library</button></p></div>
    {:else if !book}
      <p class="muted">Reading the book…</p>
    {:else if !rows.length}
      <div class="empty"><p>This book has no audio yet. Add files to it, or import its CD.</p></div>
    {:else}
      <table class="list panel outline">
        <thead><tr><th class="num"></th><th>Name</th><th class="num">Begins</th><th class="num">Length</th></tr></thead>
        <tbody>
          {#each rows as row, index (row.chapter.id)}
            {@const chapter = row.chapter}
            {#if row.disc !== undefined}
              <tr class="group"><th colspan="4" scope="rowgroup"><span class="row"><Icon name="disc" />Disc {row.disc}{book.discLengths?.[row.disc] ? ` · ${clock(book.discLengths[row.disc]!)}` : ''}</span></th></tr>
            {/if}
            <tr tabindex="0" data-row={chapter.id} aria-selected={picked.has(chapter.id)} class:hearing={hearing === chapter.id} class:over={over === chapter.id} draggable="true"
              onclick={(event) => pick(chapter.id, event)} ondragstart={(event) => drag(event, chapter.id)}
              ondragover={(event) => { event.preventDefault(); event.stopPropagation(); over = chapter.id }} ondragleave={() => (over = null)} ondrop={(event) => drop(event, chapter)}>
              <td class="num">
                <button class="btn icon plain" aria-label="Play {chapter.name}" title="Play from here" onclick={(event) => { event.stopPropagation(); player.play(id, row.start) }}>
                  <Icon name={hearing === chapter.id && player.playing ? 'wave' : 'play'} />
                </button>
              </td>
              <td>
                <span class="row">
                  <button class="btn icon plain fold" aria-expanded={open.has(chapter.id)} aria-label="Files of {chapter.name}" title={counted(chapter.files.length, 'file')}
                    onclick={(event) => { event.stopPropagation(); if (!open.delete(chapter.id)) open.add(chapter.id) }}><Icon name="down" /></button>
                  {#if chapter.artName}<img class="art" src="/api/chapters/{chapter.id}/picture?size=64&v={encodeURIComponent(chapter.artName)}" alt="" />{/if}
                  <input class="name" value={chapter.name} aria-label="Name of chapter {index + 1}" onclick={(event) => event.stopPropagation()}
                    onchange={(event) => post('chapters/rename', { chapter: chapter.id, name: event.currentTarget.value })} />
                </span>
              </td>
              <td class="num muted">{clock(row.start)}</td>
              <td class="num">{clock(row.seconds)}</td>
            </tr>
            {#if open.has(chapter.id)}
              {#each chapter.files as file (file.id)}
                <tr class="file" tabindex="0" data-row={file.id} aria-selected={picked.has(file.id)} draggable="true" onclick={(event) => pick(file.id, event)} ondragstart={(event) => drag(event, file.id)}>
                  <td class="num">
                    <button class="btn icon plain" aria-label="Play {file.name}" title="Play from here" onclick={(event) => { event.stopPropagation(); player.play(id, startOf(book, file.id)) }}><Icon name="play" /></button>
                  </td>
                  <td>
                    <span class="row"><Icon name="file" />
                      <input class="name" value={file.name} aria-label="Name of the file" onclick={(event) => event.stopPropagation()}
                        onchange={(event) => post('files/rename', { file: file.id, name: event.currentTarget.value })} />
                    </span>
                  </td>
                  <td class="num muted">{clock(startOf(book, file.id))}</td>
                  <td class="num">{clock(file.duration)}</td>
                </tr>
              {/each}
            {/if}
          {/each}
        </tbody>
      </table>
    {/if}
  </div>
</main>

{#if renumbering}
  <dialog class="ask" use:modal onclose={() => (renumbering = false)} aria-labelledby="rename-title">
    <form onsubmit={renumber}>
      <h2 id="rename-title">Rename {chapters.length ? counted(chapters.length, 'chapter') : 'every chapter'}</h2>
      <p>Each chapter is named by the pattern. <code>{'{number}'}</code> is its number, <code>{'{count}'}</code> how many there are, <code>{'{name}'}</code> the name it has now and <code>{'{title}'}</code> the book's title.</p>
      <label class="stack">Pattern<input class="field" required bind:value={pattern.format} list="patterns" /></label>
      <datalist id="patterns"><option value={'Chapter {number}'}></option><option value={'{number}'}></option><option value={'{title} {number}'}></option><option value={'{number} - {name}'}></option><option value={'Chapter {number} of {count}'}></option></datalist>
      <label class="stack">First number<input class="field" type="number" min="0" max="100000" bind:value={pattern.startNumber} /></label>
      <label><input type="checkbox" class="switch" bind:checked={pattern.padNumbers} />Write numbers with leading zeros</label>
      {#if pattern.padNumbers}<label class="stack">Digits<input class="field" type="number" min="1" max="10" bind:value={pattern.digits} /></label>{/if}
      <p class="row">
        <button class="btn" type="button" title="Take “ - subtitle” off the chapters' names" onclick={async () => { if (await post('chapters/remove-subtitles', { selection: chapters.map((chapter) => chapter.id) })) renumbering = false }}>Remove Subtitles</button>
        <span class="grow"></span>
        <button class="btn" type="button" onclick={() => (renumbering = false)}>Cancel</button>
        <button class="btn primary">Rename</button>
      </p>
    </form>
  </dialog>
{/if}
