<script lang="ts">
  // A disc's report as its rip ends: each track in doubt with a button to listen to it and what
  // each database of other people's rips said of it, then what to do. The title is the
  // dialog's when it tells of one disc, a heading of its own when of several.
  import { app } from '../lib/app.svelte'
  import { trackStart } from '../lib/discs'
  import { clock } from '../lib/format'
  import { outline } from '../lib/outline'
  import { player } from '../lib/player.svelte'
  import type { DiscReport, ServiceVerdict } from '../lib/types'
  import Icon from './Icon.svelte'

  let { report, heading = false }: { report: DiscReport; heading?: boolean } = $props()

  $effect(() => {
    app.want(report.book)
  })
  const view = $derived(app.books.get(report.book))
  const rows = $derived(view ? outline(view.book) : [])
  const bad = $derived(report.level === 'severe')

  const says = (one: ServiceVerdict) =>
    one.verdict === 'matches' ? `${one.service}: matches` : one.verdict === 'differs' ? `${one.service}: doesn't match` : `${one.service}: has no other rips of this disc`
  const placeOf = (track: number) => trackStart(rows, report.disc, track)
  const playing = (track: number) => {
    const place = placeOf(track)
    return !!place && player.playing && player.bookID === report.book && player.chapter?.chapter.id === place.row.chapter.id
  }
  function listen(track: number) {
    const place = placeOf(track)
    if (!place) return
    if (player.bookID === report.book && player.chapter?.chapter.id === place.row.chapter.id) player.toggle()
    else player.play(report.book, place.at)
  }
</script>

{#if heading}<h3 class="title" class:bad><Icon name="alert" />{report.title}</h3>{/if}
<p>{report.intro}</p>
<ul class="doubts">
  {#each report.tracks as one (one.track)}
    <li>
      {#if placeOf(one.track)}
        <button class="btn icon plain" aria-label={playing(one.track) ? 'Pause' : `Listen to track ${one.track}`} title={playing(one.track) ? 'Pause' : `Listen to track ${one.track}`}
          aria-pressed={playing(one.track)} onclick={() => listen(one.track)}><Icon name={playing(one.track) ? 'pause' : 'play'} /></button>
      {:else}
        <span></span>
      {/if}
      <span class="name">Track {one.track}{#if placeOf(one.track)}<span class="time">{clock(placeOf(one.track)?.seconds ?? 0)}</span>{/if}</span>
      <span class="checks">
        {#each one.found as found (found)}<span class="cut"><Icon name="alert" />{found}</span>{/each}
        <!-- A finding of the disc's own reading says it all when no database knew the track. -->
        {#if !one.found.length || one.services.some((service) => service.verdict !== 'unknown')}
          {#each one.services as service (service.service)}
            <span class="verdict {service.verdict}" role="img" aria-label={says(service)} title={says(service)}>
              <span class="box">{#if service.verdict === 'matches'}<Icon name="check" />{:else if service.verdict === 'differs'}<Icon name="close" />{:else}–{/if}</span>{service.service}
            </span>
          {/each}
        {/if}
      </span>
    </li>
  {/each}
</ul>
{#each report.general as line (line)}<p>{line}</p>{/each}
<p>{report.advice}</p>

<style>
  .title { display: flex; align-items: center; gap: 8px; margin-top: 14px; font-size: 14px; font-weight: 650; color: var(--text); }
  .title :global(svg) { width: 16px; height: 16px; flex: none; color: var(--warn); }
  .title.bad :global(svg) { color: var(--bad); }
  .doubts { list-style: none; margin: 10px 0 12px; padding: 4px 0; border-block: 1px solid var(--line); display: grid; }
  .doubts li { display: grid; grid-template-columns: 28px auto 1fr; align-items: center; column-gap: 8px; min-height: 34px; font-size: 13px; }
  .doubts .btn.icon { width: 28px; min-height: 28px; color: var(--muted); }
  .doubts .btn.icon :global(svg) { width: 14px; height: 14px; }
  .doubts .btn.icon[aria-pressed='true'] { color: var(--accent); }
  .name { font-weight: 550; white-space: nowrap; }
  .time { margin-left: 8px; font-weight: 400; color: var(--muted); font-variant-numeric: tabular-nums; }
  .checks { display: flex; flex-wrap: wrap; gap: 4px 12px; justify-content: flex-end; }
  .verdict { display: inline-flex; align-items: center; gap: 6px; font-size: 12.5px; color: var(--text); white-space: nowrap; }
  .box { width: 16px; height: 16px; border-radius: 4px; display: grid; place-items: center; font-size: 12px; font-weight: 700; }
  .box :global(svg) { width: 13px; height: 13px; stroke-width: 2.4; }
  .matches .box { color: var(--good); background: color-mix(in oklch, var(--good) 16%, transparent); box-shadow: inset 0 0 0 1px color-mix(in oklch, var(--good) 45%, transparent); }
  .differs .box { color: var(--bad); background: color-mix(in oklch, var(--bad) 14%, transparent); box-shadow: inset 0 0 0 1px color-mix(in oklch, var(--bad) 45%, transparent); }
  .unknown { color: var(--muted); }
  .unknown .box { box-shadow: inset 0 0 0 1px var(--line); }
  .cut { display: inline-flex; align-items: center; gap: 6px; color: var(--bad); font-size: 12.5px; }
  .cut :global(svg) { width: 14px; height: 14px; flex: none; }
</style>
