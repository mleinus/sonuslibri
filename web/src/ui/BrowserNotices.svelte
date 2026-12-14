<script lang="ts">
  // Whether this browser may show SonusLibri's notifications, and asking it. Browsers allow them
  // only on secure pages (https://, or the computer the server runs on), and ask only when a
  // person clicks.
  import Icon from './Icon.svelte'

  const supported = typeof window !== 'undefined' && window.isSecureContext && 'Notification' in window
  let permission = $state<NotificationPermission>(supported ? Notification.permission : 'denied')

  async function ask() {
    permission = await Notification.requestPermission()
  }
</script>

{#if !supported}
  <p class="state warn"><Icon name="alert" />This browser shows notifications only for pages opened at an https:// address or on the computer SonusLibri runs on.</p>
  <p class="muted small">Open SonusLibri through HTTPS, such as a reverse proxy on your server, to have them here.</p>
{:else if permission === 'granted'}
  <p class="state good"><Icon name="check" />This browser shows SonusLibri's notifications.</p>
{:else if permission === 'denied'}
  <p class="state warn"><Icon name="alert" />This browser blocks notifications from this page.</p>
  <p class="muted small">Allow them in the browser's settings for this site, then reload the page.</p>
{:else}
  <p class="muted">This browser hasn't been asked yet whether SonusLibri may show notifications.</p>
  <p class="row"><button class="btn primary" onclick={ask}>Allow Notifications…</button></p>
{/if}
