<script lang="ts">
  // Who may use the page: the password, and going with or without one.
  import { api, words } from '../lib/api'
  import { app } from '../lib/app.svelte'
  import Icon from './Icon.svelte'

  let { mode, changed }: { mode: 'local' | 'password' | 'open' | 'undecided'; changed: () => Promise<unknown> } = $props()

  let password = $state('')
  let again = $state('')
  let problem = $state('')
  let note = $state('')
  let opening = $state(false)

  async function choose(body: Record<string, string>, done: string) {
    problem = ''
    note = ''
    try {
      await api.post('/api/setup/access', body)
      password = again = ''
      opening = false
      note = done
      await app.refresh()
      await changed()
    } catch (error) {
      problem = words(error)
    }
  }

  function set(event: SubmitEvent) {
    event.preventDefault()
    if (password !== again) return void (problem = "The two passwords aren't the same.")
    choose({ choice: 'password', password }, 'The password is set. Other devices have to sign in again.')
  }
</script>

<div class="access">
  {#if mode === 'local'}
    <p class="state good"><Icon name="lock" />This server answers only the computer it runs on, so it asks for no password.</p>
  {:else if mode === 'open'}
    <p class="state warn"><Icon name="alert" />Anyone on the network can use this page, and some settings stay locked.</p>
    <p class="muted">A password can't be set from an open page. On the server, run <code>sonuslibri reset-password</code> (in Docker, start the container once with <code>RESET_PASSWORD=1</code>), then set one here.</p>
  {:else}
    <form onsubmit={set}>
      <h4>{mode === 'password' ? 'Change the password' : 'Set a password'}</h4>
      <input class="field" type="password" autocomplete="new-password" placeholder="New password" aria-label="New password" required bind:value={password} />
      <input class="field" type="password" autocomplete="new-password" placeholder="The same once more" aria-label="The new password once more" required bind:value={again} />
      <p class="row wrap">
        <button class="btn primary">{mode === 'password' ? 'Change Password' : 'Set Password'}</button>
        {#if mode === 'password'}
          <button class="btn" type="button" onclick={() => app.signOut()}>Sign Out</button>
          {#if !opening}<button class="btn danger" type="button" onclick={() => (opening = true)}>Use Without a Password…</button>{/if}
        {/if}
      </p>
    </form>
    {#if opening}
      <div class="well confirm">
        <p>Anyone on the network could then use this page, and the settings that name programs, folders and servers would lock.</p>
        <p class="row wrap">
          <button class="btn danger" onclick={() => choose({ choice: 'open' }, 'The page is now open to the network.')}>Remove the Password</button>
          <button class="btn" onclick={() => (opening = false)}>Keep It</button>
        </p>
      </div>
    {/if}
  {/if}
  {#if note}<p class="state good small" role="status">{note}</p>{/if}
  {#if problem}<p class="state bad small" role="alert">{problem}</p>{/if}
</div>
