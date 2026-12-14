<script lang="ts" generics="Choice extends string">
  // One of a few, side by side.
  import type { Snippet } from 'svelte'

  let { label, choices, value = $bindable(), onchange, option }: {
    label: string
    choices: readonly Choice[]
    value: Choice
    onchange?: () => void
    option: Snippet<[Choice]>
  } = $props()
  const name = $props.id()
</script>

<div class="segments" role="radiogroup" aria-label={label}>
  {#each choices as choice (choice)}
    <label><input type="radio" {name} value={choice} bind:group={value} {onchange} />{@render option(choice)}</label>
  {/each}
</div>
