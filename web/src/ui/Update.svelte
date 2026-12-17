<script lang="ts">
  // The foot of the sidebar while there is a newer version: which one, and how to get it. A
  // container can't replace itself, so it shows the command to run where Docker runs.
  import { app } from '../lib/app.svelte'
  import { copyText } from '../lib/copy'
  import Icon from './Icon.svelte'

  const update = $derived(app.state?.update)
  const ways = [
    { name: 'Docker Compose', command: 'docker compose pull && docker compose up -d', then: 'Run it in the folder of your docker-compose.yml.' },
    { name: 'Docker', command: 'docker pull ghcr.io/mleinus/sonuslibri:edge', then: 'Then remove the container and start it again with the command you first used.' },
  ]
  const fields = $state<(HTMLInputElement | undefined)[]>([])
  let copied = $state({ index: -1, words: '' })

  async function copy(index: number, command: string) {
    const done = await copyText(command, fields[index])
    copied = { index, words: done ? 'Copied.' : 'Select the command and copy it.' }
  }
</script>

{#if update}
  <button class="update" popovertarget="update-panel" aria-label="Update available: version {update.version}. You have {app.about?.version}">
    <Icon name="update" />
    <span><b>Update Available</b><span class="muted small">{app.about?.version} → {update.version}</span></span>
  </button>
  <div id="update-panel" class="panel" popover role="dialog" aria-labelledby="update-title" ontoggle={() => (copied = { index: -1, words: '' })}>
    <div>
      <h2 id="update-title">Update to {update.version}</h2>
      <p class="muted small">You have {app.about?.version}. Run the command in a terminal on the computer SonusLibri runs on.</p>
    </div>
    {#each ways as way, index (way.name)}
      <section>
        <h3>{way.name}</h3>
        <p class="row">
          <input bind:this={fields[index]} class="field grow" readonly aria-label="Command for {way.name}" value={way.command} onfocus={(event) => event.currentTarget.select()} />
          <button class="btn" aria-label="Copy the command for {way.name}" onclick={() => copy(index, way.command)}>Copy</button>
        </p>
        <p class="muted small" role="status">{copied.index === index ? copied.words : way.then}</p>
      </section>
    {/each}
    <section>
      <h3>Unraid</h3>
      <p class="muted small">Choose Docker → Check for Updates, then apply update.</p>
    </section>
    <p><a class="small" href={update.page} target="_blank" rel="noreferrer">What’s New</a></p>
  </div>
{/if}

<style>
  .update {
    b { display: block; font-weight: 600; color: var(--accent); }
    .small { display: block; font-size: 11.5px; }
    :global(svg) { color: var(--accent); }
  }
  .panel {
    position: fixed; inset: auto auto 12px calc(var(--side, 208px) + 6px); width: min(500px, 100vw - 24px); max-height: calc(100dvh - 24px); overflow: auto;
    margin: 0; border: 0; padding: 16px 18px; color: var(--text); white-space: normal;
    &:popover-open { display: grid; gap: 14px; }
    h2 { font-size: 15px; font-weight: 600; }
    h3 { padding: 0; font-size: 12.5px; font-weight: 600; color: var(--text); }
    section { display: grid; gap: 4px; }
    input { font: 12.5px ui-monospace, SFMono-Regular, Menlo, monospace; min-width: 0; }
    .btn { display: inline-flex; width: auto; padding: 0 14px; border-radius: var(--r-m); }
    @media (max-width: 820px) { inset: auto 12px 12px; width: auto; }
  }
</style>
