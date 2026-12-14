import { api } from './api'

/// How a book's sound is made (the server's AudioSettings).
export interface AudioSettings {
  preset: string
  encoder: 'aac' | 'he-aac'
  dataRate: number
  channels: number
  sampleRate: number
  passthrough: boolean
}

/// What a book is made into (the server's AudiobookOptions).
export interface AudiobookOptions {
  audio: AudioSettings
  format: 'm4a' | 'm4b'
  partStyle: string
  partCount?: number
  levelVolume?: boolean
}

/// A quality to choose; the fixed ones come with their numbers.
export interface QualityChoice {
  id: string
  title: string
  audio?: Pick<AudioSettings, 'encoder' | 'dataRate' | 'channels' | 'sampleRate'>
}

export interface MakingChoices {
  presets: QualityChoice[]
  partStyles: { id: string; title: string; help: string; counted: boolean }[]
}

/// The sound settings once a quality is chosen: a fixed choice brings its numbers, which
/// the server checks against its name; Same as Source and Custom keep the numbers there are.
export const chosen = (audio: AudioSettings, choice: QualityChoice): AudioSettings => ({ ...audio, ...choice.audio, preset: choice.id })

type Busy = {
  activity: { kind: string } | null
  rips: unknown[]
  queue: { adds: number; waiting: string[]; creating: string[] }
  finding: { hearing: unknown[] } | null
}

/// How many things run or wait on the server, for the Queue's count.
export function underWay(state: Busy | null | undefined): number {
  if (!state) return 0
  // A book being made is the running job itself.
  const running = state.activity && !(state.activity.kind === 'creating' && state.queue.creating.length) ? 1 : 0
  return running + state.rips.length + state.queue.adds + state.queue.waiting.length + state.queue.creating.length + (state.finding?.hearing.length ?? 0)
}

/// A made file's name, from its path on the server.
export const fileName = (path: string) => path.split(/[\\/]/).pop() ?? path

let choices: Promise<MakingChoices> | undefined
/// The choices an audiobook is made with; they are the same for as long as the server runs.
export const makingChoices = () => (choices ??= api.get<MakingChoices>('/api/audiobook-choices').catch((error) => {
  choices = undefined
  throw error
}))
