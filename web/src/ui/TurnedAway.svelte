<script lang="ts">
  // Who the server turned away lately, each with a button that adds their network to the ones let in.
  import { api, words } from '../lib/api'
  import { seenAt, type TurnedAway } from '../lib/settings'

  let { approve }: { approve: (address: string) => Promise<unknown> } = $props()

  let seen = $state<TurnedAway[]>([])
  let problem = $state('')

  async function read() {
    try {
      seen = (await api.get<{ turnedAway: TurnedAway[] }>('/api/access/turned-away')).turnedAway
    } catch (error) {
      problem = words(error)
    }
  }
  read()

  async function take(address: string) {
    problem = ''
    try {
      await approve(address)
    } catch (error) {
      problem = words(error)
    }
    await read()
  }
</script>

{#if seen.length || problem}
  <div class="setting wide">
    <div class="about">
      <span class="title">Turned away lately</span>
      <p class="muted small">Approve a network you know, and it joins the list above.</p>
    </div>
    <div class="control">
      {#if seen.length}
        <table class="rows seen" aria-label="Turned away lately">
          <tbody>
            {#each seen as away (away.address)}
              <tr>
                <td><code>{away.address}</code></td>
                <td class="muted small">{seenAt(away)}</td>
                <td><button class="btn" onclick={() => take(away.address)}>Approve Network</button></td>
              </tr>
            {/each}
          </tbody>
        </table>
      {/if}
      {#if problem}<p class="state bad small" role="alert">{problem}</p>{/if}
    </div>
  </div>
{/if}
