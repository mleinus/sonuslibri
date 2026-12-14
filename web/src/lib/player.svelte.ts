import { app } from './app.svelte'
import { locate, outline } from './outline'
import type { Book } from './types'

/// Listening to a book in the page: one file at a time, laid end to end on the book's own
/// timeline, so a moment is always "so far into the book".
class Player {
  /// The book being heard; null when the player is put away.
  bookID = $state<string | null>(null)
  /// How far into the book the sound is, in seconds.
  at = $state(0)
  playing = $state(false)
  problem = $state('')

  private audio: HTMLAudioElement | null = null
  /// Where the piece sounding (a file, or a chapter cut from one) ends in the book, and the
  /// file on disk that is loaded.
  private ends = 0
  private source = ''
  /// Where the loaded sound begins in the file on disk. A file the server converts as it
  /// plays can't be wound: it is asked for again from the moment wanted, and begins there.
  private from = 0
  /// Where the file on disk begins in the book, so a moment is this plus how far into it.
  private origin = 0
  /// Counts loads, so that a file still loading when another is asked for is let go.
  private loads = 0

  book = $derived<Book | undefined>(this.bookID ? app.books.get(this.bookID)?.book : undefined)
  seconds = $derived(this.book ? this.book.chapters.reduce((sum, chapter) => sum + chapter.files.reduce((all, file) => all + file.duration, 0), 0) : 0)
  /// The chapter sounding now.
  chapter = $derived(this.book ? outline(this.book).findLast((row) => row.start <= this.at + 0.05) : undefined)

  private element(): HTMLAudioElement {
    if (this.audio) return this.audio
    const audio = new Audio()
    audio.preload = 'auto'
    audio.ontimeupdate = () => {
      // Loading or winding, the sound isn't at the moment wanted yet.
      if (audio.seeking || audio.readyState < HTMLMediaElement.HAVE_METADATA) return
      this.at = this.origin + this.from + audio.currentTime
      // A chapter cut from a longer file ends before the file does: on to what follows it in the book.
      if (!audio.paused && this.at >= this.ends - 0.02) this.seek(this.ends, true)
    }
    audio.onplay = () => (this.playing = true)
    audio.onpause = () => (this.playing = false)
    audio.onended = () => {
      if (this.book) this.seek(this.ends, true)
      else this.close()
    }
    audio.onerror = () => {
      this.playing = false
      this.problem = "This file can't be played here."
    }
    return (this.audio = audio)
  }

  /// Starts the book's sound at a moment of it.
  async play(book: string, at = 0) {
    await app.want(book)
    this.bookID = book
    this.seek(at, true)
  }

  /// Moves to a moment of the book: within the file loaded when it holds the moment, else by
  /// loading the file that does.
  seek(at: number, play = this.playing) {
    const book = this.book
    if (!book) return
    const place = locate(book, Math.max(0, at))
    const audio = this.element()
    this.problem = ''
    if (!place) {
      // Past the end: the book is over.
      audio.pause()
      this.at = this.seconds
      return
    }
    this.at = place.start + place.offset
    this.ends = place.ends
    this.origin = place.start - (place.inFile - place.offset)
    const loaded = this.source === place.source && audio.getAttribute('src') !== null
    if (loaded && Math.abs(this.from + audio.currentTime - place.inFile) < 0.5) {
      // Already there: the next chapter goes on in the same file.
    } else if (loaded && Number.isFinite(audio.duration) && this.from === 0) {
      audio.currentTime = place.inFile
    } else {
      this.load(place.file, place.source, place.inFile, play, loaded && audio.readyState >= HTMLMediaElement.HAVE_METADATA && !Number.isFinite(audio.duration))
      return
    }
    if (play) audio.play().catch(() => (this.playing = false))
  }

  /// Loads a file from a moment of it. Whether the server converts it is learnt from the
  /// first answer, unless it is known already.
  private load(file: string, source: string, inFile: number, play: boolean, converted: boolean) {
    const audio = this.element()
    const load = ++this.loads
    const address = `/api/files/${file}/audio`
    this.source = source
    const ask = (from: number) => {
      this.from = from
      audio.src = from > 0 ? `${address}?t=${from.toFixed(2)}` : address
      if (play) audio.play().catch(() => (this.playing = false))
    }
    audio.onloadedmetadata = () => {
      if (load !== this.loads) return
      audio.onloadedmetadata = null
      if (Number.isFinite(audio.duration)) {
        if (inFile > 0) audio.currentTime = inFile
      } else if (inFile > 0 && this.from === 0) {
        ask(inFile)
      }
    }
    ask(converted ? inFile : 0)
  }

  toggle() {
    const audio = this.element()
    if (audio.paused) audio.play().catch(() => (this.playing = false))
    else audio.pause()
  }

  skip(by: number) {
    this.seek(Math.min(Math.max(0, this.at + by), Math.max(0, this.seconds - 0.5)))
  }

  /// To the chapter before or after the one sounding; back goes to this one's start first.
  step(by: -1 | 1) {
    const book = this.book
    if (!book) return
    const rows = outline(book)
    const now = rows.findLastIndex((row) => row.start <= this.at + 0.05)
    if (by < 0 && this.at - (rows[now]?.start ?? 0) > 3) return this.seek(rows[now]!.start)
    const to = rows[now + by]
    if (to) this.seek(to.start)
  }

  close() {
    this.audio?.pause()
    this.audio?.removeAttribute('src')
    this.source = ''
    this.bookID = null
    this.at = 0
  }
}

export const player = new Player()
