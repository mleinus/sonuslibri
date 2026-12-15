<script lang="ts">
  // The token another program (the Mac app) uses this server with. It is shown once, when created.
  import { api, words } from '../lib/api'
  import Icon from './Icon.svelte'

  /// The page is open to everyone on the network: anyone here can replace the token.
  let { open = false }: { open?: boolean } = $props()

  let kept = $state<{ exists: boolean; why?: string } | null>(null)
  let token = $state('')
  let problem = $state('')
  let note = $state('')
  let replacing = $state(false)

  async function read() {
    try {
      kept = await api.get<{ exists: boolean; why?: string }>('/api/access/token')
    } catch (error) {
      problem = words(error)
    }
  }
  read()

  async function act(work: () => Promise<unknown>, done: string) {
    problem = note = ''
    replacing = false
    try {
      await work()
      note = done
    } catch (error) {
      problem = words(error)
    }
    await read()
  }

  const make = () => act(async () => {
    token = (await api.post<{ token: string }>('/api/access/token')).token
  }, '')

  const remove = () => act(async () => {
    await api.del('/api/access/token')
    token = ''
  }, 'The token is taken away. A program using it can no longer reach this server.')

  async function copy() {
    try {
      await navigator.clipboard.writeText(token)
      note = 'Copied.'
    } catch {
      // A page not served over https may not write the clipboard: the field is there to copy from.
      note = 'Select the token and copy it.'
    }
  }
</script>

<div class="access">
  <p class="muted">The Mac app can import CDs with this server's drive. It needs this server's address and a token created here.</p>
  {#if kept?.why}
    <p class="state small"><Icon name="lock" />{kept.why}</p>
  {:else if kept}
    <p class="row wrap"><span class="muted">Address</span><code>{location.origin}</code></p>
    {#if token}
      <div class="well confirm">
        <p class="row">
          <input class="field grow" readonly aria-label="The token" value={token} onfocus={(event) => event.currentTarget.select()} />
          <button class="btn" onclick={copy}>Copy</button>
        </p>
        <p class="small muted">It is shown only now. Enter it in the Mac app's Settings, under CD Import.</p>
      </div>
    {:else if kept.exists}
      <p class="state good"><Icon name="done" />A token is in use.</p>
    {/if}
    {#if replacing}
      <div class="well confirm">
        <p>The program using the old token stops reaching this server until it is given the new one.</p>
        <p class="row wrap"><button class="btn danger" onclick={make}>Create a New Token</button><button class="btn" onclick={() => (replacing = false)}>Keep the Old One</button></p>
      </div>
    {:else}
      <p class="row wrap">
        {#if kept.exists}
          <button class="btn" onclick={() => (replacing = true)}>Create a New Token…</button>
          <button class="btn danger" onclick={remove}>Take the Token Away</button>
        {:else}
          <button class="btn primary" onclick={make}>Create a Token</button>
        {/if}
      </p>
    {/if}
    {#if open}<p class="muted small">Without a password, anyone who can open this page can create a new token here, and the old one then stops working.</p>{/if}
  {/if}
  {#if note}<p class="state good small" role="status">{note}</p>{/if}
  {#if problem}<p class="state bad small" role="alert">{problem}</p>{/if}
</div>
