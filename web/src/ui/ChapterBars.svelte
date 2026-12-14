<script lang="ts">
  // The book's chapters as a bar and, under it on the same scale, a catalogue recording's in a
  // quieter colour: whether the two are the same length and break in the same places shows at a
  // glance. Chapters that don't line up with the other list are drawn in the warning colour.
  import { clock, counted } from '../lib/format'
  import { lengthOf, tolerance, type Mark } from '../lib/found'

  let { ours, theirs, source, off }: { ours: Mark[]; theirs?: Mark[]; source?: string; off?: { ours: number[]; theirs: number[] } } = $props()

  const ourLength = $derived(lengthOf(ours))
  const theirLength = $derived(theirs ? lengthOf(theirs) : 0)
  const scale = $derived(Math.max(ourLength, theirLength, 1))
  // Where the shorter one ends, marked across the longer when they differ noticeably.
  const shorter = $derived(!theirs || Math.abs(ourLength - theirLength) <= tolerance ? null : Math.min(ourLength, theirLength))
  const tracks = $derived([
    { name: 'Yours', marks: ours, length: ourLength, off: new Set(off?.ours ?? []), mine: true },
    ...(theirs ? [{ name: source ?? 'Catalogue', marks: theirs, length: theirLength, off: new Set(off?.theirs ?? []), mine: false }] : []),
  ])
  const percent = (seconds: number) => `${(seconds / scale) * 100}%`
</script>

<div class="bars">
  {#each tracks as track (track.name)}
    <div class="label" aria-hidden="true"><b>{track.name}</b><span>{clock(track.length)} · {track.marks.length}</span></div>
    <div class="track" class:mine={track.mine} role="img" aria-label="{track.name}: {clock(track.length)}, {counted(track.marks.length, 'chapter')}{track.off.size ? `, ${track.off.size} not lining up with the other list` : ''}">
      {#each track.marks as mark, index (index)}
        <span aria-hidden="true" class:off={track.off.has(index)} style:left={percent(mark.start)} style:width="max(1px, calc({percent(mark.duration)} - 1px))"
              title={`${mark.title}\nStarts ${clock(mark.start)} · ${clock(mark.duration)} long${track.off.has(index) ? "\nDoesn't line up with the other list" : ''}`}></span>
      {/each}
      {#if shorter !== null && track.length > shorter}<i aria-hidden="true" style:left={percent(shorter)} title="The other one ends here, at {clock(shorter)}"></i>{/if}
    </div>
  {/each}
  {#if tracks.some((track) => track.off.size)}
    <p class="legend"><span></span>Chapters that start or end more than {tolerance} s from the other list's</p>
  {/if}
</div>

<style>
  .bars { display: grid; grid-template-columns: 96px minmax(0, 1fr); gap: 6px 8px; align-items: center; }
  .label { display: grid; justify-items: end; line-height: 1.2; b { font-size: 12px; font-weight: 650; } span { font-size: 11px; color: var(--muted); } }
  .track {
    position: relative; height: 20px; border-radius: 6px; overflow: hidden; background: var(--sunk); box-shadow: var(--sink);
    --fill: color-mix(in oklch, var(--muted) 45%, transparent); --off: color-mix(in oklch, var(--warn) 55%, transparent);
    &.mine { --fill: var(--accent); --off: var(--warn); }
    span { position: absolute; inset-block: 0; background: var(--fill); }
    span.off { background: var(--off); }
    i { position: absolute; inset-block: 0; width: 2px; margin-left: -1px; background: var(--text); }
  }
  .legend {
    grid-column: 2; display: flex; align-items: center; gap: 6px; font-size: 11.5px; color: var(--muted);
    span { width: 10px; height: 10px; border-radius: 2px; background: var(--warn); }
  }
</style>
