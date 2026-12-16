<script lang="ts">
  // What this server and the Macs that use it lend each other. Each side decides for what is
  // its own: here, this server's CD drive, and whether it listens on a Mac that shares that.
  import { api, words } from '../lib/api'
  import { app } from '../lib/app.svelte'

  interface Sharing {
    drive: boolean
    listening: boolean
    waits: boolean
    /// What listens on this computer, such as Whisper; left out when nothing does.
    listensHere?: string
    macs: { name: string; here: boolean; listening: boolean }[]
  }

  let sharing = $state<Sharing | null>(null)
  let problem = $state('')
  let version = $state(0)

  async function read() {
    try {
      sharing = await api.get<Sharing>('/api/access/sharing')
    } catch (error) {
      problem = words(error)
    }
  }
  // A Mac that comes or goes changes what can be used.
  const macs = $derived(JSON.stringify((app.state?.services ?? []).filter((one) => one.id.startsWith('mac')).map((one) => [one.id, one.standing, one.detail])))
  $effect(() => {
    if (macs) read()
  })

  async function set(change: Partial<Pick<Sharing, 'drive' | 'listening' | 'waits'>>) {
    problem = ''
    try {
      await api.put('/api/access/sharing', change)
    } catch (error) {
      problem = words(error)
      version += 1
    }
    await read()
  }

  const lender = $derived(sharing?.macs.find((mac) => mac.here && mac.listening))
  const here = $derived(sharing?.macs.find((mac) => mac.here))
  const lent = $derived(lender ? `Available on ${lender.name}` : here ? `Not shared by ${here.name}. Turn it on there, in Settings under Services.` : 'No Mac is connected. Open SonusLibri on the Mac, with this server set up in Settings under Services.')
</script>

{#if sharing}
  {#key version}
    <section class="panel group">
      <h3>Share with other programs</h3>
      <div class="setting">
        <div class="about">
          <label for="share-drive">CD drive</label>
          <p class="muted small">A program with the token can import CDs in this server's drive.</p>
        </div>
        <div class="control"><input id="share-drive" type="checkbox" class="switch" checked={sharing.drive} onchange={(event) => set({ drive: event.currentTarget.checked })} /></div>
      </div>
    </section>
    <section class="panel group">
      <h3>Use from your Mac</h3>
      <div class="setting" class:off={!lender && !sharing.listening}>
        <div class="about">
          <label for="use-listening">Listening</label>
          <p class="muted small">{lent}</p>
        </div>
        <div class="control"><input id="use-listening" type="checkbox" class="switch" checked={sharing.listening} disabled={!lender && !sharing.listening} onchange={(event) => set({ listening: event.currentTarget.checked })} /></div>
      </div>
      {#if sharing.listening}
        <div class="setting">
          <div class="about">
            <label for="mac-away">When the Mac is away</label>
            {#if !sharing.listensHere}<p class="muted small">Nothing on this server can listen, so books wait for the Mac.</p>{/if}
          </div>
          <div class="control">
            <select id="mac-away" class="field" disabled={!sharing.listensHere} onchange={(event) => set({ waits: event.currentTarget.value === 'wait' })}>
              <option value="here" selected={!!sharing.listensHere && !sharing.waits}>Listen here with {sharing.listensHere ?? 'a speech model'}</option>
              <option value="wait" selected={!sharing.listensHere || sharing.waits}>Wait for the Mac</option>
            </select>
          </div>
        </div>
      {/if}
      {#if problem}<p class="state bad small" role="alert">{problem}</p>{/if}
    </section>
  {/key}
{/if}
