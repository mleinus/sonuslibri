<script lang="ts">
  // One setting, drawn with the control its kind calls for. A change is saved at once;
  // one the server refuses is said under the row and the control shows the kept value again.
  import { words } from '../lib/api'
  import { control, writable, type DiscService, type Setting, type ShelfFolder } from '../lib/settings'
  import Icon from './Icon.svelte'

  let { setting, save, libraries = [], said = null }: {
    setting: Setting
    /// A reason already shown above the rows; a row locked for it doesn't repeat it.
    said?: string | null
    save: (value: unknown) => Promise<unknown>
    /// A home server's library folders, once its connection has been checked.
    libraries?: ShelfFolder[]
  } = $props()

  const id = $props.id()
  const drawn = $derived(control(setting))
  const off = $derived(!writable(setting))
  // Long controls get the row's whole width under the label.
  const wide = $derived(['checks', 'pattern', 'tags', 'offsets', 'services'].includes(drawn))
  let problem = $state('')
  let version = $state(0)
  let entry = $state('')
  let drive = $state('')
  let samples = $state(0)

  async function put(value: unknown) {
    problem = ''
    try {
      await save(value)
    } catch (error) {
      problem = words(error)
      version += 1
    }
  }

  // A pattern the server refused stays as typed, so it can be put right.
  let draft = $state<string | null>(null)
  let patternField = $state<HTMLInputElement>()
  async function putPattern(value: string) {
    draft = value
    await put(value)
    if (!problem) draft = null
  }

  const list = $derived(Array.isArray(setting.value) ? (setting.value as unknown[]) : [])
  const offsets = $derived(drawn === 'offsets' && setting.value ? (setting.value as Record<string, number>) : {})
  const services = $derived(drawn === 'services' ? (list as DiscService[]) : [])
  const library = $derived(drawn === 'library' ? (setting.value as ShelfFolder | null) : null)
  const folders = $derived(library && !libraries.some((one) => one.folderID === library.folderID) ? [library, ...libraries] : libraries)

  function addTag() {
    const name = entry.trim()
    if (!name || list.includes(name)) return
    entry = ''
    put([...list, name])
  }

  function addOffset() {
    if (!drive.trim()) return
    put({ ...offsets, [drive.trim()]: samples })
    drive = ''
    samples = 0
  }

  const without = (map: Record<string, number>, name: string) => Object.fromEntries(Object.entries(map).filter(([key]) => key !== name))
  const changed = (service: DiscService, change: Partial<DiscService>) => services.map((one) => (one.id === service.id ? { ...one, ...change } : one))

  let adding = $state<DiscService | null>(null)
  function addService(event: SubmitEvent) {
    event.preventDefault()
    if (!adding) return
    put([...services, adding])
    adding = null
  }
</script>

<div class="setting" class:wide class:off>
  <div class="about">
    <label for={id}>{setting.label}</label>
    {#if setting.help}<p class="muted small">{setting.help}</p>{/if}
    {#if setting.locked && drawn !== 'fixed'}<p class="state warn small"><Icon name="lock" />{setting.why && setting.why !== said ? setting.why : 'Locked'}</p>{/if}
    {#if problem}<p class="state bad small" role="alert">{problem}</p>{/if}
  </div>
  {#key version}
    <div class="control">
      {#if drawn === 'switch'}
        <input {id} type="checkbox" class="switch" checked={!!setting.value} disabled={off} onchange={(event) => put(event.currentTarget.checked)} />
      {:else if drawn === 'select'}
        <select {id} class="field" disabled={off} onchange={(event) => put(setting.choices?.find((one) => String(one.value) === event.currentTarget.value)?.value)}>
          {#each setting.choices ?? [] as choice (choice.value)}
            <option value={String(choice.value)} selected={choice.value === setting.value}>{choice.label}</option>
          {/each}
        </select>
      {:else if drawn === 'checks'}
        <div class="checks" role="group" aria-label={setting.label}>
          {#each setting.choices ?? [] as choice, index (choice.value)}
            <label>
              <input id={index === 0 ? id : undefined} type="checkbox" checked={list.includes(choice.value)} disabled={off}
                onchange={(event) => put(event.currentTarget.checked ? [...list, choice.value] : list.filter((one) => one !== choice.value))} />
              {choice.label}
            </label>
          {/each}
        </div>
      {:else if drawn === 'colour'}
        <input {id} type="color" value={String(setting.value ?? '#000000')} disabled={off} onchange={(event) => put(event.currentTarget.value.toUpperCase())} />
      {:else if drawn === 'text'}
        <input {id} class="field" type="text" spellcheck="false" autocomplete="off" value={String(setting.value ?? '')} placeholder={setting.prompt ?? ''} disabled={off}
          onchange={(event) => put(event.currentTarget.value)} />
      {:else if drawn === 'pattern'}
        <span class="row pattern">
          <input {id} bind:this={patternField} class="field" type="text" spellcheck="false" autocomplete="off" value={draft ?? String(setting.value ?? '')}
            placeholder={setting.prompt ?? ''} disabled={off} aria-invalid={draft !== null && !!problem}
            onchange={(event) => putPattern(event.currentTarget.value)} />
          <select class="field" aria-label="Add a tag to {setting.label}" disabled={off}
            onchange={(event) => { const tag = event.currentTarget.value; event.currentTarget.value = ''; putPattern((patternField?.value ?? '') + tag) }}>
            <option value="">Add Tag</option>
            {#each setting.choices ?? [] as choice (choice.value)}<option value={choice.value}>{choice.label}</option>{/each}
          </select>
        </span>
      {:else if drawn === 'number'}
        <span class="row">
          <input {id} class="field number" type="number" min={setting.min} max={setting.max} step={setting.step} value={Number(setting.value ?? 0)} disabled={off}
            onchange={(event) => put(event.currentTarget.valueAsNumber)} />
          {#if setting.unit}<span class="muted">{setting.unit}</span>{/if}
        </span>
      {:else if drawn === 'secret'}
        <span class="row">
          <input {id} class="field" type="password" autocomplete="off" placeholder={setting.value ? 'One is kept. Type a new one to replace it.' : (setting.prompt ?? 'Not set')} disabled={off}
            onchange={(event) => { put(event.currentTarget.value); event.currentTarget.value = '' }} />
          {#if setting.value && !off}<button class="btn" onclick={() => put('')}>Forget</button>{/if}
        </span>
      {:else if drawn === 'library'}
        <select {id} class="field" disabled={off || !folders.length} onchange={(event) => put(folders.find((one) => one.folderID === event.currentTarget.value) ?? null)}>
          <option value="" selected={!library}>{folders.length ? 'None chosen' : 'Check the connection to list them'}</option>
          {#each folders as folder (folder.folderID)}
            <option value={folder.folderID} selected={folder.folderID === library?.folderID}>{folder.libraryName}: {folder.path}</option>
          {/each}
        </select>
      {:else if drawn === 'tags'}
        <div class="field tags">
          {#each list as name, index (index)}
            <span>{name}<button aria-label="Remove {name}" disabled={off} onclick={() => put(list.filter((one) => one !== name))}><Icon name="close" /></button></span>
          {/each}
          <input {id} bind:value={entry} disabled={off} placeholder={setting.prompt ?? 'Add a name'} onkeydown={(event) => { if (event.key === 'Enter') addTag() }} onblur={addTag} />
        </div>
      {:else if drawn === 'offsets'}
        <table class="rows">
          <tbody>
            {#each Object.entries(offsets) as [name, value] (name)}
              <tr>
                <td>{name}</td>
                <td><input class="field number" type="number" min="-5000" max="5000" {value} aria-label="Read offset of {name}, in samples" disabled={off}
                  onchange={(event) => put({ ...offsets, [name]: event.currentTarget.valueAsNumber })} /></td>
                <td><button class="btn icon plain" aria-label="Forget the offset of {name}" title="Forget" disabled={off} onclick={() => put(without(offsets, name))}><Icon name="close" /></button></td>
              </tr>
            {/each}
            <tr>
              <td><input {id} class="field" placeholder="Drive, as it names itself" bind:value={drive} disabled={off} /></td>
              <td><input class="field number" type="number" min="-5000" max="5000" aria-label="Read offset in samples" bind:value={samples} disabled={off} /></td>
              <td><button class="btn" disabled={off || !drive.trim()} onclick={addOffset}>Add</button></td>
            </tr>
          </tbody>
        </table>
      {:else if drawn === 'services'}
        <table class="rows">
          <tbody>
            {#each services as service (service.id)}
              <tr>
                <td><input type="checkbox" class="switch" checked={service.enabled} aria-label="Ask {service.name}" disabled={off} onchange={(event) => put(changed(service, { enabled: event.currentTarget.checked }))} /></td>
                <td><b>{service.name}</b> <span class="muted small">{service.kind}</span><br /><span class="muted small address">{service.address}</span></td>
                <td><button class="btn icon plain" aria-label="Remove {service.name}" title="Remove" disabled={off} onclick={() => put(services.filter((one) => one.id !== service.id))}><Icon name="close" /></button></td>
              </tr>
            {/each}
          </tbody>
        </table>
        {#if adding}
          <form class="add" onsubmit={addService}>
            <select class="field" aria-label="Kind of service" bind:value={adding.kind}><option>MusicBrainz</option><option>CDDB</option></select>
            <input class="field" placeholder="Name" aria-label="Name" required bind:value={adding.name} />
            <input class="field" type="url" placeholder="https://…" aria-label="Address" required bind:value={adding.address} />
            {#if adding.kind === 'CDDB'}<input class="field" placeholder="Greeting (user and host), if it asks for one" aria-label="Greeting" bind:value={adding.greeting} />{/if}
            <span class="row"><button class="btn primary">Add</button><button class="btn" type="button" onclick={() => (adding = null)}>Cancel</button></span>
          </form>
        {:else}
          <button {id} class="btn" disabled={off || services.length >= 20}
            onclick={() => (adding = { id: `${Date.now().toString(36)}-${Math.random().toString(36).slice(2, 8)}`, kind: 'MusicBrainz', name: '', address: '', greeting: '', enabled: true })}>
            <Icon name="plus" />Add a Service
          </button>
        {/if}
      {:else}
        <span {id} class="muted">{setting.why ?? 'Not changed here.'}</span>
      {/if}
    </div>
  {/key}
</div>
