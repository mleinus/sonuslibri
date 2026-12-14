import { api } from './api'

/// The CD drives the server may use. They are not part of the state, so they are read
/// when the page starts and when Import CD opens.
class Drives {
  names = $state<string[]>([])

  async read() {
    try {
      const got = await api.get<{ drives: { device: string; name: string | null; canOpen: boolean }[] }>('/api/drives')
      this.names = got.drives.filter((drive) => drive.canOpen).map((drive) => drive.name ?? drive.device)
    } catch {
      // Not signed in yet, or the server is away: asked again when Import CD opens.
    }
  }
}

export const drives = new Drives()
