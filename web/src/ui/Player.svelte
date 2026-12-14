<script lang="ts">
  // The bar at the foot of the window while a book is being heard.
  import { app } from '../lib/app.svelte'
  import { clock } from '../lib/format'
  import { player } from '../lib/player.svelte'
  import { route } from '../lib/route.svelte'
  import Cover from './Cover.svelte'
  import Icon from './Icon.svelte'

  // A book removed (here or in another window) while it sounds: the sound ends with it,
  // or it would play on with nothing on the page to stop it.
  $effect(() => {
    if (player.bookID && !player.book) player.close()
  })

  const summary = $derived(app.state?.library.books.find((book) => book.id === player.bookID))
</script>

{#if player.bookID && player.book}
  <footer class="player" aria-label="Player">
    <button class="now" title="Show this book's chapters" onclick={() => route.go(`book/${player.bookID}`)}>
      {#if summary}<Cover id={summary.id} title={summary.title} picture={summary.cover} size={80} />{/if}
      <span><b>{player.chapter?.chapter.name || 'Untitled chapter'}</b><small class="muted">{player.book.metadata.title || 'Untitled'}</small></span>
    </button>
    <div class="row controls">
      <button class="btn icon plain" aria-label="Previous chapter" title="Previous chapter" onclick={() => player.step(-1)}><Icon name="prev" /></button>
      <button class="btn icon plain" aria-label="Back 15 seconds" title="Back 15 seconds" onclick={() => player.skip(-15)}><Icon name="rewind" /></button>
      <button class="btn icon primary" aria-label={player.playing ? 'Pause' : 'Play'} onclick={() => player.toggle()}><Icon name={player.playing ? 'pause' : 'play'} /></button>
      <button class="btn icon plain" aria-label="Forward 30 seconds" title="Forward 30 seconds" onclick={() => player.skip(30)}><Icon name="ahead" /></button>
      <button class="btn icon plain" aria-label="Next chapter" title="Next chapter" onclick={() => player.step(1)}><Icon name="next" /></button>
    </div>
    <div class="row scrub">
      <span class="small muted">{clock(player.at)}</span>
      <input type="range" min="0" max={player.seconds} step="1" value={player.at} aria-label="Place in the book" aria-valuetext={clock(player.at)}
        onchange={(event) => player.seek(event.currentTarget.valueAsNumber)} />
      <span class="small muted">{clock(player.seconds)}</span>
      {#if player.problem}<span class="state bad small" role="alert">{player.problem}</span>{/if}
      <button class="btn icon plain" aria-label="Close the player" title="Close" onclick={() => player.close()}><Icon name="close" /></button>
    </div>
  </footer>
{/if}
