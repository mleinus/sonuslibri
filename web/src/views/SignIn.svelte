<script lang="ts">
  import { api, ApiError, words } from '../lib/api'
  import { app } from '../lib/app.svelte'

  let password = $state('')
  let problem = $state('')
  let busy = $state(false)
  let wait = $state(0)

  async function signIn(event: SubmitEvent) {
    event.preventDefault()
    busy = true
    problem = ''
    try {
      await api.post('/api/session', { password })
      await app.start()
    } catch (error) {
      problem = words(error)
      if (error instanceof ApiError && error.retryAfter) countDown(error.retryAfter)
    } finally {
      busy = false
    }
  }

  function countDown(seconds: number) {
    wait = seconds
    const timer = setInterval(() => {
      wait -= 1
      if (wait <= 0) {
        clearInterval(timer)
        problem = ''
      }
    }, 1000)
  }
</script>

<main class="door">
  <form class="panel" onsubmit={signIn}>
    <h1>SonusLibri</h1>
    <label for="password">Password</label>
    <!-- svelte-ignore a11y_autofocus -->
    <input id="password" class="field" type="password" autocomplete="current-password" autofocus required bind:value={password} aria-describedby="said" />
    <p id="said" class="said" role="alert">{problem}{wait > 0 ? ` Try again in ${wait} s.` : ''}</p>
    <button class="btn primary large" disabled={busy || wait > 0 || !password}>Sign In</button>
  </form>
</main>

<style>
  .door { min-height: 100dvh; display: grid; place-items: center; padding: 20px; }
  form { display: grid; gap: 10px; width: min(360px, 100%); padding: 28px; }
  h1 { font-size: 22px; font-weight: 680; margin-bottom: 8px; }
  label { font-size: 13px; color: var(--muted); }
  .said { min-height: 1.45em; font-size: 13px; color: var(--bad); }
</style>
