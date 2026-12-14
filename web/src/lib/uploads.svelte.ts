import { api, words } from './api'
import { page } from './page.svelte'
import { batchId, sendable, type Picked, type Sendable } from './sending'

/// Everything in what was dropped, folders walked through. The entries have to be taken
/// from the drop while it happens; reading them can wait.
export function dropped(transfer: DataTransfer): Promise<Picked[]> {
  const entries = [...transfer.items].flatMap((item) => item.webkitGetAsEntry() ?? [])
  // A browser that gives no entries still gives the files themselves (folders are then left out).
  if (!entries.length) return Promise.resolve([...transfer.files].map((file) => ({ file, path: '' })))
  const walk = async (entry: FileSystemEntry): Promise<Picked[]> => {
    if (entry.isFile) {
      const file = await new Promise<File>((resolve, reject) => (entry as FileSystemFileEntry).file(resolve, reject))
      return [{ file, path: entry.fullPath }]
    }
    const reader = (entry as FileSystemDirectoryEntry).createReader()
    const inside: FileSystemEntry[] = []
    // A folder is read a batch at a time until a batch comes back empty.
    for (;;) {
      const batch = await new Promise<FileSystemEntry[]>((resolve, reject) => reader.readEntries(resolve, reject))
      if (!batch.length) break
      inside.push(...batch)
    }
    return (await Promise.all(inside.map(walk))).flat()
  }
  return Promise.all(entries.map(walk)).then((all) => all.flat())
}

/// Files or a folder chosen in the browser's own dialog.
export function choose(folder: boolean): Promise<Picked[]> {
  return new Promise((resolve) => {
    const input = document.createElement('input')
    input.type = 'file'
    input.multiple = true
    input.webkitdirectory = folder
    input.onchange = () => resolve([...(input.files ?? [])].map((file) => ({ file, path: file.webkitRelativePath })))
    input.oncancel = () => resolve([])
    input.click()
  })
}

/// Sending audio from this computer to the server: one batch at a time, a file at a time,
/// and then added as a picked folder is.
class Uploads {
  /// What is being sent now, for the window to show.
  job = $state<{ name: string; at: number; of: number; fraction: number } | null>(null)
  private request: XMLHttpRequest | null = null
  private stopped = false

  async send(picked: Picked[], into: string) {
    if (!picked.length) return
    if (this.job) return page.say('Files are already being sent; these can be added when that is done.')
    let can: Sendable
    try {
      can = await api.get<Sendable>('/api/uploads')
    } catch (error) {
      return page.say(words(error))
    }
    const { send, left } = sendable(picked, can)
    const skipped = [
      left.other ? `${left.other} that ${left.other === 1 ? "isn't" : "aren't"} audio` : '',
      left.large ? `${left.large} too large to send from a browser` : '',
    ].filter(Boolean).join(' and ')
    if (!send.length) return page.say(`Nothing to add: ${skipped || 'no files'}.`)

    const batch = batchId()
    const total = send.reduce((sum, one) => sum + one.file.size, 0) || 1
    let sent = 0
    this.stopped = false
    try {
      for (const [index, one] of send.entries()) {
        this.job = { name: one.name, at: index + 1, of: send.length, fraction: sent / total }
        const query = new URLSearchParams({ name: one.name, folder: one.folder })
        await this.put(`/api/uploads/${batch}?${query}`, one.file, (loaded) => {
          if (this.job) this.job.fraction = (sent + loaded) / total
        })
        sent += one.file.size
      }
      await api.post(`/api/uploads/${batch}/add`, { into })
      if (skipped) page.say(`Left out: ${skipped}.`)
    } catch (error) {
      api.del(`/api/uploads/${batch}`).catch(() => {})
      page.say(this.stopped ? 'Stopped. Nothing was added.' : `${words(error)} Nothing was added.`)
    } finally {
      this.job = null
      this.request = null
    }
  }

  stop() {
    this.stopped = true
    this.request?.abort()
  }

  /// One file, with how much of it has gone (which `fetch` can't say).
  private put(address: string, file: File, progress: (loaded: number) => void): Promise<void> {
    return new Promise((resolve, reject) => {
      const request = new XMLHttpRequest()
      this.request = request
      request.open('PUT', address)
      request.upload.onprogress = (event) => progress(event.loaded)
      request.onload = () => {
        if (request.status >= 200 && request.status < 300) return resolve()
        let said = `The server answered ${request.status}.`
        try {
          said = JSON.parse(request.responseText).error ?? said
        } catch {
          // Not JSON: the status says what there is to say.
        }
        reject(new Error(said))
      }
      request.onerror = () => reject(new Error("The server can't be reached."))
      request.onabort = () => reject(new Error('Stopped.'))
      request.send(file)
    })
  }
}

export const uploads = new Uploads()
