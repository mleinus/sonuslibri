<script lang="ts">
  // What the engine wants said or answered before it goes on: its alerts and its questions,
  // one at a time. Another page may answer first; then it goes from here too.
  import { api } from '../lib/api'
  import { attempt } from '../lib/actions'
  import { app } from '../lib/app.svelte'
  import { page } from '../lib/page.svelte'
  import { route } from '../lib/route.svelte'
  import DiscReport from './DiscReport.svelte'
  import Icon from './Icon.svelte'

  const alert = $derived(app.state?.alert ?? null)
  const question = $derived(alert ? undefined : app.state?.questions[0])
  let remember = $state(false)

  // Shown above everything else, and Esc is not an answer: closing is by the buttons.
  function modal(dialog: HTMLDialogElement) {
    dialog.showModal()
    dialog.oncancel = (event) => event.preventDefault()
  }

  const dismiss = () => attempt(() => api.post('/api/alert/dismiss'))
  // A disc's report: its title leads the dialog; several discs' reports each have their own.
  const reports = $derived(alert?.discs ?? [])
  const lead = $derived(reports.length === 1 ? reports[0] : undefined)

  const answer = (id: string, choice: string) => {
    attempt(() => api.post(`/api/questions/${id}`, { choice, remember }))
    remember = false
  }
</script>

{#if alert}
  {#key alert.id}
    <dialog class="ask" use:modal aria-labelledby="ask-title">
      {#if reports.length}
        <h2 id="ask-title" class="titled" class:bad={reports.some((one) => one.level === 'severe')}><Icon name="alert" />{lead?.title ?? alert.title}</h2>
        {#each reports as report (report.book + report.disc)}<DiscReport {report} heading={!lead} />{/each}
        <p class="row">
          {#if lead}<button class="btn" onclick={() => { dismiss(); route.go(`book/${lead.book}`) }}>Show the Book</button>{/if}
          <button class="btn primary" onclick={dismiss}>OK</button>
        </p>
      {:else}
        <h2 id="ask-title">{alert.title}</h2>
        <p>{alert.message}</p>
        <p class="row"><button class="btn primary" onclick={dismiss}>OK</button></p>
      {/if}
    </dialog>
  {/key}
{:else if question}
  {#key question.id}
    <dialog class="ask" use:modal aria-labelledby="ask-title">
      <h2 id="ask-title">{question.title}</h2>
      <p>{question.message}</p>
      {#if question.canRemember}<label><input type="checkbox" class="switch" bind:checked={remember} />Do the same from now on</label>{/if}
      <p class="row">
        {#each question.choices as choice, index (choice.id)}
          <button class="btn" class:danger={choice.destructive} class:primary={index === 0 && !choice.destructive} onclick={() => answer(question.id, choice.id)}>{choice.label}</button>
        {/each}
      </p>
    </dialog>
  {/key}
{:else if page.asking}
  {@const asking = page.asking}
  <dialog class="ask" use:modal aria-labelledby="ask-title">
    <h2 id="ask-title">{asking.title}</h2>
    <p>{asking.message}</p>
    <p class="row">
      <button class="btn" onclick={() => (page.asking = null)}>Cancel</button>
      <button class="btn" class:danger={asking.danger} class:primary={!asking.danger} onclick={() => { page.asking = null; asking.run() }}>{asking.button}</button>
    </p>
  </dialog>
{/if}
