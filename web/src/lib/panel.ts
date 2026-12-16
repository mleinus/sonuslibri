import type { Activity, PluginWork } from './types'

/// One thing going on, as the status panel in the toolbar shows it.
export interface Going {
  kind: 'rip' | 'activity' | 'heard' | 'plugin'
  icon: 'disc' | 'puzzle' | 'wave'
  title: string
  step: string
  timeLeft?: string
  fraction?: number
  /// All of it, for who rests the pointer on it.
  about: string
  stopping?: boolean
  /// The plugin's work, or the book being listened to: what Stop needs.
  id?: string
  book?: string
}

export interface Doing {
  rips: Activity[]
  activity: Activity | null
  plugins: PluginWork[]
  heard?: { words: string; fraction?: number; book: string }
}

const rip = (one: Activity): Going => ({
  kind: 'rip',
  icon: 'disc',
  title: one.askedBy ? `Ripping for ${one.askedBy}` : one.title,
  step: one.askedBy ? one.step : '',
  timeLeft: one.timeLeft,
  fraction: one.fraction,
  about: one.title,
})

/// What the panel shows: the server's own work first; with none, what it does for others or
/// what a plugin does. What isn't in the panel is a small icon beside it.
export function shown({ rips, activity, plugins, heard }: Doing): { main?: Going; aside: Going[] } {
  const own = rips.find((one) => !one.askedBy)
  const main: Going | undefined = own
    ? rip(own)
    : activity
      ? { kind: 'activity', icon: 'wave', title: activity.title, step: activity.step, fraction: activity.fraction, about: activity.step || activity.title, stopping: activity.canceled }
      : heard
        ? { kind: 'heard', icon: 'wave', title: heard.words, step: '', fraction: heard.fraction, about: heard.words, book: heard.book }
        : undefined
  const others: Going[] = [
    ...plugins.map((one): Going => ({
      kind: 'plugin', icon: 'puzzle', title: one.name, step: one.canceled ? 'Stopping…' : one.text, fraction: one.fraction, about: `${one.name}: ${one.text}`, stopping: one.canceled, id: one.id,
    })),
    ...rips.filter((one) => one.askedBy).map(rip),
  ]
  return main ? { main, aside: others } : { main: others[0], aside: others.slice(1) }
}
