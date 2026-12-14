<script lang="ts">
  // A book's picture, or its first letter on a colour of its own until it has one.
  let { id, title, picture, size = 400 }: { id: string; title: string; picture?: string; size?: number } = $props()

  const hue = $derived([...id].reduce((sum, letter) => (sum * 31 + letter.charCodeAt(0)) % 360, 7))
  // The picture's name changes when the picture does, so the address does too.
  const address = $derived(picture ? `/api/books/${id}/cover?size=${size}&v=${encodeURIComponent(picture)}` : '')
</script>

{#if address}
  <img class="cover" src={address} alt="Cover of {title || 'the book'}" loading="lazy" />
{:else}
  <span class="cover" style:--tint="oklch(0.45 0.11 {hue})" role="img" aria-label="No cover yet"><span>{(title || '?').slice(0, 1).toUpperCase()}</span></span>
{/if}

