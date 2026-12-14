<script lang="ts">
  import { undo } from '../lib/actions'
  import { page } from '../lib/page.svelte'
  import { uploads } from '../lib/uploads.svelte'
</script>

<div role="status" aria-live="polite">
  {#if uploads.job}
    {@const job = uploads.job}
    <div class="panel toast">
      <span>Sending {job.at} of {job.of}</span>
      <progress value={job.fraction} aria-label="Sent so far"></progress>
      <button class="btn" onclick={() => uploads.stop()}>Stop</button>
    </div>
  {:else if page.toast}
    <div class="panel toast">
      <span>{page.toast.words}</span>
      {#if page.toast.undo}<button class="btn" onclick={() => { page.toast = null; undo() }}>Undo</button>{/if}
    </div>
  {/if}
</div>
