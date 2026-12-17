import type { DiscsView } from './discs'
import type { AudiobookOptions } from './making'
import type { FindingView } from './review'

// The shapes the server sends (Sources/SonusLibriServer/Wire.swift). Optional means the key
// is left out when there is nothing; `| null` means the key is always there.

export type AccessMode = 'local' | 'password' | 'open' | 'undecided'

export interface About {
  name: string
  version: string
  system: string
  setupDone: boolean
  access: AccessMode
  signedIn: boolean
}

export type Created = 'notCreated' | 'upToDate' | 'detailsChanged' | 'audioChanged'

export interface BookSummary {
  id: string
  title: string
  author: string
  narrator: string
  series?: string
  seriesNumber?: string
  cover?: string
  chapters: number
  seconds: number
  created: Created
  queued: boolean
  creating: boolean
  /// What it lacks before it is a finished audiobook.
  issues: ('title' | 'author' | 'cover' | 'chapters')[]
  detailsMissing: string[]
  nextStep?: BookAction
  checklist: ChecklistLine[]
  chapterText: string
  addedThisSession: boolean
  review: boolean
  genres: string[]
  year?: number
  discs: number
}

/// Something the page can do for a book: the server names it, the page knows how.
export interface BookAction {
  id: 'details' | 'cover' | 'findChapters' | 'reviewChapters' | 'editChapters' | 'create' | 'updateDetails' | 'markComplete' | 'updateOriginals'
  title: string
}

export interface ChecklistLine {
  state: 'done' | 'attention' | 'part' | 'todo' | 'waiting' | 'busy' | 'review'
  text: string
  action?: BookAction
}

export interface Activity {
  kind: 'adding' | 'ripping' | 'creating' | 'sending'
  title: string
  step: string
  fraction?: number
  timeLeft?: string
  canceled: boolean
  resumable: boolean
  discKey?: string
  disc?: number
  bookID?: string
  /// The Mac a disc is ripped for, when one asked for it.
  askedBy?: string
}

/// A plugin at work, and what it says of it.
export interface PluginWork {
  id: string
  name: string
  text: string
  fraction?: number
  canceled: boolean
}

export interface Question {
  id: string
  kind: 'language' | 'sources' | 'replace'
  title: string
  message: string
  choices: { id: string; label: string; destructive: boolean }[]
  books: string[]
  canRemember: boolean
}

export interface StateView {
  revision: number
  library: { name: string; books: BookSummary[] }
  activity: Activity | null
  rips: Activity[]
  plugins: PluginWork[]
  queue: { paused: boolean; adds: number; waiting: string[]; creating: string[] }
  status: { text: string; files: string[] } | null
  alert: { id: string; title: string; message: string; discs?: DiscReport[] } | null
  canUndo: boolean
  canRedo: boolean
  questions: Question[]
  discs: DiscsView
  finding: FindingView | null
  services: ServiceStatus[]
  /// A newer version of the program, when there is one.
  update: { version: string; page: string } | null
}

/// How a service set up in Settings is doing, as its icon shows it.
export interface ServiceStatus {
  id: string
  name: string
  standing: 'checking' | 'up' | 'away' | 'trouble'
  words: string
  detail: string
  /// False when it was asked and nothing came back.
  answering: boolean
  lastSeen?: string
}

export interface Metadata {
  title: string
  author: string
  narratedBy: string
  /// One or more genres, separated by commas.
  genre: string
  description: string
  seriesName?: string
  seriesNumber?: string
  seriesCount?: string
  /// A two-letter language code.
  language?: string
  edition?: 'Unabridged' | 'Abridged'
}

/// One audio file of a chapter. It is played from `/api/files/{id}/audio`.
export interface AudioFile {
  id: string
  name: string
  duration: number
  /// Where this piece begins in the file on disk, when one file holds several chapters.
  clipStart?: number
  /// The file on disk, as the library names it: the same for every piece cut from it.
  storedName?: string
  /// The disc it was ripped from, in a set.
  disc?: number
  /// The disc's track it holds, for a file per track.
  track?: number
}

export interface Chapter {
  id: string
  name: string
  files: AudioFile[]
  /// Its own picture, when it has one.
  artName?: string
}

export interface Book {
  id: string
  metadata: Metadata
  coverArtName?: string
  chapters: Chapter[]
  /// By disc number.
  discLengths?: Record<string, number>
  discChecks?: Record<string, DiscCheck>
  buildOptions: AudiobookOptions
  /// Where the audiobook's files were made, on the server.
  builtFiles?: string[]
}

/// A book in full, as `GET /api/books/{id}` and the `book` event give it.
export interface BookView {
  book: Book
  created: Created
  seconds: number
  parts: { index: number; start: number; seconds: number; chapters: number }[]
  audio: string
  audioNote?: string
  estimatedBytes: number
  sources: { source: string; fields: string[] }[]
}

export interface Tool {
  name: string
  needed: boolean
  for: string
  set: string
  path: string | null
  version: string | null
}

export interface Drive {
  device: string
  name: string | null
  canOpen: boolean
  why: string | null
  on: boolean
  added: boolean
  offset: number | null
}

export interface Folder {
  id: string
  label: string
  path: string
  fixed: boolean
  mustWrite: boolean
  canWrite: boolean
  why: string | null
}

/// `GET /api/setup`: what the first visit walks through.
export interface SetupView {
  done: boolean
  steps: ('tools' | 'drives' | 'folders' | 'access')[]
  tools: { tools: Tool[]; locked: string | null }
  drives: { drives: Drive[]; locked: string | null; connected: { name: string; offset: number | null; note: string }[] }
  folders: { folders: Folder[]; account: string; locked: string | null }
  access: { needed: boolean; choice: 'password' | 'open' | null; note: string | null }
}

/// `GET /api/tools`: the programs, the drives and what hears speech.
export interface ToolsView {
  tools: Tool[]
  locked: string | null
  makesHEAAC: boolean
  drives: Drive[]
  speech: { plugins: { id: string; name: string; on: boolean }[]; ready: string | null; modelsFolder: string; models: string[] }
}

/// What one database of other people's rips said of a track.
export interface ServiceVerdict {
  service: string
  verdict: 'matches' | 'differs' | 'unknown'
}

/// A track in doubt after its disc was ripped.
export interface TrackCheck {
  track: number
  services: ServiceVerdict[]
  /// What the disc's own reading found, in a few words each.
  found: string[]
  severe: boolean
  carefully: boolean
}

/// How a disc's rip went: its light, what was found, and the tracks in doubt (none for discs
/// checked before there were these).
export interface DiscCheck {
  level: 'good' | 'minor' | 'severe'
  notes: string[]
  tracks?: TrackCheck[]
}

/// What is said of a disc whose checks found something, as its rip ends.
export interface DiscReport {
  book: string
  disc: number
  level: 'good' | 'minor' | 'severe'
  title: string
  intro: string
  tracks: TrackCheck[]
  lines: string[]
  general: string[]
  advice: string
}
