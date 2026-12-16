<script lang="ts">
  // Settings: the server's sections in its order, each setting drawn from what it says it is.
  import { api, words } from '../lib/api'
  import { help } from '../lib/help.svelte'
  import { route } from '../lib/route.svelte'
  import { features, sectionsWithPlugins, type SettingsView } from '../lib/settings'
  import type { SetupView, ToolsView } from '../lib/types'
  import { sourceNames } from '../lib/found'
  import AccessCard from '../ui/AccessCard.svelte'
  import AddService from '../ui/AddService.svelte'
  import BrowserNotices from '../ui/BrowserNotices.svelte'
  import SharingCard from '../ui/SharingCard.svelte'
  import TokenCard from '../ui/TokenCard.svelte'
  import TurnedAway from '../ui/TurnedAway.svelte'
  import Drives from '../ui/Drives.svelte'
  import Folders from '../ui/Folders.svelte'
  import Icon from '../ui/Icon.svelte'
  import Models from '../ui/Models.svelte'
  import PluginCard from '../ui/PluginCard.svelte'
  import Programs from '../ui/Programs.svelte'
  import SettingRow from '../ui/SettingRow.svelte'

  /// Counts the token's changes: a first one starts with nothing shared.
  let tokens = $state(0)
  let view = $state<SettingsView | null>(null)
  let tools = $state<ToolsView | null>(null)
  let setup = $state<SetupView | null>(null)
  let problem = $state('')

  const sections = $derived(view ? sectionsWithPlugins(view.sections, view.plugins) : [])
  const current = $derived(sections.find((section) => section.id === route.parts[1]) ?? sections[0])
  const shown = $derived(features(current?.plugins ?? []))
  // Help opens at the guide's section with this section's name.
  $effect(() => {
    help.settingsTitle = current?.title
    return () => (help.settingsTitle = undefined)
  })
  // Metadata starts with its catalogues, as on the Mac; elsewhere the features come last.
  const featuresFirst = $derived(current?.id === 'bookInfo')

  // Nothing tells the page when a setting changes: it is read again after each change (one
  // switch can add or remove other settings).
  async function load() {
    try {
      view = await api.get<SettingsView>('/api/settings')
      problem = ''
      // A service's icon follows what was just changed there.
      if (route.parts[1] === 'services') api.post('/api/services/check').catch(() => {})
    } catch (error) {
      problem = words(error)
    }
  }
  load()

  // What a section offers may have changed since it was read: a speech model fetched under
  // Tools is a choice under Services. One still being fetched is waited for there.
  const section = $derived(current?.id)
  let opened: string | undefined
  $effect(() => {
    if (opened && section && section !== opened) load()
    opened = section
    if (section !== 'services') return
    let timer: ReturnType<typeof setTimeout> | undefined
    let fetching = false, left = false
    const look = async () => {
      const { models } = await api.get<{ models: { downloading: boolean }[] }>('/api/speech/models').catch(() => ({ models: [] }))
      if (left) return
      const now = models.some((model) => model.downloading)
      if (fetching && !now) load()
      fetching = now
      if (now) timer = setTimeout(look, 2000)
    }
    look()
    return () => {
      left = true
      clearTimeout(timer)
    }
  })

  // The parts that aren't plain settings are asked for when their section is opened.
  $effect(() => {
    const id = current?.id
    if (id === 'tools' || id === 'cds') api.get<ToolsView>('/api/tools').then((answer) => (tools = answer), (error) => (problem = words(error)))
    if (id === 'output') api.get<SetupView>('/api/setup').then((answer) => (setup = answer), (error) => (problem = words(error)))
  })

  async function save(key: string, value: unknown) {
    await api.put(`/api/settings/${encodeURIComponent(key)}`, { value })
    await load()
    if (key.startsWith('tool.')) tools = await api.get<ToolsView>('/api/tools')
  }
</script>

<main class="main settings">
  <nav aria-label="Settings">
    <button class="btn plain back" onclick={() => route.go('')}><Icon name="back" />Library</button>
    <h1>Settings</h1>
    <ul>
      {#each sections as section (section.id)}
        <li><button aria-current={section.id === current?.id ? 'page' : undefined} onclick={() => route.go(`settings/${section.id}`)}>{section.title}</button></li>
      {/each}
    </ul>
  </nav>
  <div class="sheet">
    {#if problem}<p class="state bad" role="alert">{problem}</p>{/if}
    {#if !view}
      {#if !problem}<p class="muted">Reading the settings…</p>{/if}
    {:else if current}
      <h2>{current.title}</h2>
      {#if view.access.locked}<p class="state warn small"><Icon name="lock" />{view.access.locked}</p>{/if}

      {#if current.id === 'tools' && tools}
        <section class="panel group">
          <h3>Programs</h3>
          <Programs tools={tools.tools} />
          {#if !tools.makesHEAAC}<p class="muted small">This FFmpeg can't make HE-AAC, so the “Smaller Files” qualities are made as AAC, at twice the size.</p>{/if}
        </section>
      {/if}

      {#snippet featureCards()}
        {#if shown.services > 0 && shown.added.length === 0}
          <section class="panel group none">
            <Icon name="server" />
            <h3>No services</h3>
            <p class="muted">Send the audiobooks you make to {sourceNames(shown.addable.map((service) => service.name))}.</p>
            <AddService services={shown.addable} changed={load} start />
          </section>
        {/if}
        {#each shown.added as plugin (plugin.id)}
          <section class="panel group"><PluginCard {plugin} said={view?.access.locked ?? null} changed={load} /></section>
        {/each}
        {#if shown.addable.length > 0 && shown.added.length > 0}
          <div class="row adding">
            <AddService services={shown.addable} changed={load} start />
            <p class="muted small">Removing a service stops sending to it; its address and token are kept should you add it again.</p>
          </div>
        {/if}
        {#each shown.others as plugin (plugin.id)}
          <section class="panel group"><PluginCard {plugin} said={view?.access.locked ?? null} changed={load} /></section>
        {/each}
      {/snippet}

      {#if featuresFirst}{@render featureCards()}{/if}

      {#each current.groups as group, index (index)}
        <section class="panel group">
          {#if group.title}<h3>{group.title}</h3>{/if}
          {#if group.note}<p class="muted small">{group.note}</p>{/if}
          {#each group.settings as setting (setting.key)}
            <SettingRow {setting} said={view.access.locked} save={(value) => save(setting.key, value)} />
            {#if setting.key === 'access.networks'}
              <TurnedAway locked={!!setting.locked} approve={(address) => save(setting.key, [...(Array.isArray(setting.value) ? setting.value : []), address])} />
            {/if}
          {/each}
        </section>
      {/each}

      {#if current.id === 'notifications'}
        <section class="panel group">
          <h3>This browser</h3>
          <BrowserNotices />
        </section>
      {/if}
      {#if current.id === 'output' && setup}
        <section class="panel group">
          <h3>Folders</h3>
          <Folders bind:folders={setup.folders.folders} account={setup.folders.account} locked={setup.folders.locked} />
        </section>
      {/if}
      {#if current.id === 'cds' && tools}
        <section class="panel group">
          <h3>CD drives</h3>
          <Drives bind:drives={tools.drives} locked={tools.locked} />
        </section>
      {/if}
      {#if current.id === 'tools'}
        <section class="panel group">
          <h3>Speech models</h3>
          <p class="muted small">A model lets SonusLibri hear where chapters begin and what a book is called. Larger ones hear better and take longer.</p>
          <Models />
        </section>
      {/if}
      {#if current.id === 'access'}
        <section class="panel group">
          <h3>Password</h3>
          <AccessCard mode={view.access.name} changed={load} />
        </section>
        <section class="panel group">
          <h3>Other programs</h3>
          {#key view.access.name}<TokenCard open={view.access.name === 'open'} changed={() => (tokens += 1)} />{/key}
        </section>
        {#key tokens}<SharingCard />{/key}
      {/if}

      {#if !featuresFirst}{@render featureCards()}{/if}
    {/if}
  </div>
</main>
