<script lang="ts">
  // The first visit: one thing per screen, in the order the server gives.
  import { api, words } from '../lib/api'
  import { app } from '../lib/app.svelte'
  import { blocked, setupSteps, type SetupStep } from '../lib/setup'
  import type { SetupView } from '../lib/types'
  import Drives from '../ui/Drives.svelte'
  import Folders from '../ui/Folders.svelte'
  import Models from '../ui/Models.svelte'
  import Programs from '../ui/Programs.svelte'

  const titles: Record<SetupStep, string> = { access: 'Who may use this page?', tools: 'Programs', drives: 'CD drives', folders: 'Folders' }

  let setup = $state<SetupView | null>(null)
  let problem = $state('')
  let busy = $state(false)
  let at = $state(0)
  let choice = $state<'password' | 'open'>('password')
  let password = $state('')
  let again = $state('')

  const steps = $derived(setup ? setupSteps(setup) : [])
  const step = $derived(steps[Math.min(at, steps.length - 1)])
  const last = $derived(at >= steps.length - 1)
  const stuck = $derived(!!setup && blocked(setup))

  async function load() {
    try {
      setup = await api.get<SetupView>('/api/setup')
      problem = ''
    } catch (error) {
      problem = words(error)
    }
  }
  load()

  async function act(work: () => Promise<unknown>) {
    busy = true
    problem = ''
    try {
      await work()
    } catch (error) {
      problem = words(error)
    } finally {
      busy = false
    }
  }

  function protect(event: SubmitEvent) {
    event.preventDefault()
    if (choice === 'password' && password !== again) return void (problem = "The two passwords aren't the same.")
    // Once chosen, this step leaves the list and the next one takes its place.
    act(async () => {
      await api.post('/api/setup/access', choice === 'password' ? { choice, password } : { choice })
      await app.refresh()
      await load()
    })
  }

  const next = () => act(async () => {
    await load()
    at += 1
  })

  const finish = () => act(async () => {
    await api.post('/api/setup/done')
    await app.start()
  })
</script>

<main class="setup">
  <div class="panel group">
    <header>
      <h1>Set up SonusLibri</h1>
      {#if steps.length > 1 && step !== 'access'}<p class="muted small" aria-live="polite">Step {Math.min(at, steps.length - 1) + 1} of {steps.length}</p>{/if}
    </header>
    {#if !setup}
      <p class={problem ? 'state bad' : 'muted'} role={problem ? 'alert' : undefined}>{problem || 'Asking the server…'}</p>
      {#if problem}<p><button class="btn" onclick={load}>Try Again</button></p>{/if}
    {:else if step === 'access'}
      <form onsubmit={protect}>
        <h2>{titles.access}</h2>
        <p class="muted">This server can be reached from other computers on the network.</p>
        <label class="option"><input type="radio" bind:group={choice} value="password" /><span><b>Set a password</b>Asked for once on each device.</span></label>
        {#if choice === 'password'}
          <input class="field" type="password" autocomplete="new-password" placeholder="Password" aria-label="Password" required bind:value={password} />
          <input class="field" type="password" autocomplete="new-password" placeholder="The same once more" aria-label="The password once more" required bind:value={again} />
        {/if}
        <label class="option"><input type="radio" bind:group={choice} value="open" /><span><b>Use without a password</b>Anyone on the network can use it. Some settings then stay locked.</span></label>
        {#if setup.access.note}<p class="muted small">{setup.access.note}</p>{/if}
        <p class="state bad small" role="alert">{problem}</p>
        <p class="row"><button class="btn primary large" disabled={busy}>Continue</button></p>
      </form>
    {:else}
      <h2>{step ? titles[step] : 'Ready'}</h2>
      {#if step === 'tools'}
        <p class="muted">SonusLibri uses these to read, convert and listen to audio.</p>
        <Programs tools={setup.tools.tools} locked={setup.tools.locked} edit changed={load} />
        <h3>Speech models (optional)</h3>
        <p class="muted small">With one, SonusLibri can hear where chapters begin. It can also be fetched later in Settings.</p>
        <Models />
      {:else if step === 'drives'}
        <p class="muted">Switch on the drives SonusLibri should watch for audio CDs.</p>
        <Drives bind:drives={setup.drives.drives} locked={setup.drives.locked} />
      {:else if step === 'folders'}
        <p class="muted">Where the library, the finished audiobooks and music are kept.</p>
        <Folders bind:folders={setup.folders.folders} account={setup.folders.account} locked={setup.folders.locked} />
        {#if stuck}<p class="state bad small">A folder SonusLibri must write to can't be written. Put that right, then check again.</p>{/if}
      {/if}
      <p class="state bad small" role="alert">{problem}</p>
      <p class="row">
        {#if at > 0}<button class="btn large" disabled={busy} onclick={() => (at -= 1)}>Back</button>{/if}
        <span class="grow"></span>
        {#if last}
          <button class="btn primary large" disabled={busy || stuck} onclick={finish}>Start Using SonusLibri</button>
        {:else}
          <button class="btn primary large" disabled={busy} onclick={next}>Continue</button>
        {/if}
      </p>
    {/if}
  </div>
</main>

<style>
  .setup { min-height: 100dvh; display: grid; place-items: center; padding: 20px; }
  .panel { width: min(640px, 100%); padding: 28px; gap: 16px; }
  header { display: flex; justify-content: space-between; align-items: baseline; gap: 12px; }
  h1 { font-size: 22px; font-weight: 680; }
  h2 { font-size: 16px; font-weight: 650; }
  .option { display: grid; grid-template-columns: auto 1fr; gap: 10px; align-items: start; cursor: pointer; }
  .option b { display: block; font-weight: 600; color: var(--text); }
  .option span { color: var(--muted); }
  input[type='radio'] { accent-color: var(--accent); margin-top: 3px; }
  [role='alert']:empty { display: none; }
</style>
