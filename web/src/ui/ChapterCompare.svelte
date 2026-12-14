<script lang="ts">
  // The book's chapters beside a catalogue's list, line by line: names and starts, how far
  // apart the starts are, and which names differ, as the list would be used (split at its
  // times, or its names put on the book's chapters in order). Compared by time, a chapter only
  // the catalogue has can be added to the book's own.
  import Icon from './Icon.svelte'
  import { clock } from '../lib/format'
  import { apart, tolerance, type Comparison } from '../lib/found'

  let { comparison, inOrder, add }: { comparison: Comparison; inOrder: boolean; add?: (index: number) => void } = $props()

  const source = $derived(comparison.source)
  const symbol = (line: Comparison['lines'][number]) =>
    !line.ours ? { icon: 'more', tone: '', words: `Only in ${source}` }
    : !line.theirs ? { icon: 'less', tone: '', words: 'Only in your chapters' }
    : line.sameName ? { icon: 'done', tone: 'good', words: 'Same name' } : { icon: 'renamed', tone: 'warn', words: 'The names differ' }
</script>

<div class="compare">
  <h3>Your Chapters and {source}'s</h3>
  <p class="muted">{comparison.summary}</p>
  <div class="scroll">
    <table>
      <thead><tr><th><span class="spoken">Agreement</span></th><th>Your chapter</th><th class="num">Starts</th><th>{source}</th><th class="num">Starts</th><th class="num">Apart</th></tr></thead>
      <tbody>
        {#each comparison.lines as line (`${line.ours?.index}-${line.theirs?.index}`)}
          {@const mark = symbol(line)}
          <tr>
            <td class="sym {mark.tone}" title={mark.words}><Icon name={mark.icon} /><span class="spoken">{mark.words}</span></td>
            {#if !line.ours && line.theirs && line.at !== null && add}
              <td><span class="missing"><i class="muted">Not in yours</i><button class="btn small" title="Add “{line.theirs.title}” to your chapters, starting at {clock(line.at)}" onclick={() => add(line.theirs!.index)}>Add</button></span></td>
              <td class="num muted"><i>{clock(line.at)}</i></td>
            {:else}
              <td title={line.ours?.title}>{#if line.ours}{line.ours.title}{:else}<i class="muted">Not in yours</i>{/if}</td>
              <td class="num muted">{line.ours ? clock(line.ours.start) : ''}</td>
            {/if}
            <td class:warn={line.ours && line.theirs && !line.sameName} title={line.theirs?.title}>{#if line.theirs}{line.theirs.title}{:else}<i class="muted">Not in {source}</i>{/if}</td>
            <td class="num muted">{line.theirs ? clock(line.theirs.start) : ''}</td>
            <td class="num" class:warn={line.offset !== null && Math.abs(line.offset) > tolerance} class:muted={line.offset === null || Math.abs(line.offset) <= tolerance}>{line.offset === null ? '' : apart(line.offset)}</td>
          </tr>
        {/each}
      </tbody>
    </table>
  </div>
  <p class="muted small">{inOrder ? `Names only: ${source}'s names go on your chapters in order, and your times stay.` : `Split at their times: chapters starting within ${tolerance} s of each other are taken as the same break.`}</p>
  {#if add && !inOrder && comparison.lines.some((line) => !line.ours)}
    <p class="muted small">Add puts a chapter your list is missing in where it starts, cutting the chapter it falls in. Undo takes it back.</p>
  {/if}
</div>

<style>
  .compare { display: grid; gap: 8px; }
  h3 { font-size: 15px; font-weight: 650; }
  .scroll { max-height: min(420px, 55vh); overflow: auto; border-radius: var(--r-s); background: var(--sunk); box-shadow: var(--sink); }
  table { font-size: 13px; }
  th { position: sticky; top: 0; background: var(--sunk); text-align: left; font-size: 12px; font-weight: 600; color: var(--muted); padding: 7px 8px; border-bottom: 1px solid var(--line); }
  td { padding: 4px 8px; max-width: 190px; overflow: hidden; text-overflow: ellipsis; white-space: nowrap; border-bottom: 1px solid color-mix(in oklch, var(--line) 50%, transparent); }
  .num { text-align: right; width: 1%; }
  .sym { width: 1%; color: var(--muted); :global(svg) { width: 16px; height: 16px; display: block; } }
  .good { color: var(--good); }
  .warn { color: var(--warn); }
  .missing { display: flex; align-items: center; gap: 8px; }
  .btn.small { min-height: 22px; padding: 0 10px; font-size: 12px; }
</style>
