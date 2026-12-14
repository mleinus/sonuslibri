/// The engine names its sounds as the Mac's system sounds. A page has none of those files,
/// so each is a few notes of its own; a name not listed here gets the plain two.
export interface Tone {
  hertz: number
  seconds: number
}

const known: Record<string, Tone[]> = {
  Glass: [{ hertz: 1568, seconds: 0.35 }],
  Hero: [{ hertz: 784, seconds: 0.12 }, { hertz: 1047, seconds: 0.12 }, { hertz: 1319, seconds: 0.3 }],
  Ping: [{ hertz: 1319, seconds: 0.25 }],
  Pop: [{ hertz: 880, seconds: 0.08 }],
  Purr: [{ hertz: 392, seconds: 0.3 }],
  Submarine: [{ hertz: 523, seconds: 0.4 }],
  Tink: [{ hertz: 2093, seconds: 0.1 }],
  Basso: [{ hertz: 147, seconds: 0.35 }],
  Funk: [{ hertz: 330, seconds: 0.12 }, { hertz: 262, seconds: 0.2 }],
  Sosumi: [{ hertz: 659, seconds: 0.12 }, { hertz: 523, seconds: 0.25 }],
}
const plain: Tone[] = [{ hertz: 880, seconds: 0.14 }, { hertz: 1175, seconds: 0.28 }]

export function tones(name: string): Tone[] {
  if (!name) return []
  return known[name] ?? plain
}

let context: AudioContext | null = null

/// Plays a sound's notes. A browser keeps a page silent until the person has clicked or typed
/// in it; a sound asked for before that is not heard, as it would not be with the tab muted.
export function chime(name: string) {
  const notes = tones(name)
  if (!notes.length || typeof AudioContext === 'undefined') return
  context ??= new AudioContext()
  if (context.state === 'suspended') void context.resume().catch(() => {})
  let at = context.currentTime + 0.02
  for (const note of notes) {
    const voice = context.createOscillator()
    const level = context.createGain()
    voice.type = 'sine'
    voice.frequency.value = note.hertz
    level.gain.setValueAtTime(0, at)
    level.gain.linearRampToValueAtTime(0.18, at + 0.01)
    level.gain.exponentialRampToValueAtTime(0.001, at + note.seconds)
    voice.connect(level).connect(context.destination)
    voice.start(at)
    voice.stop(at + note.seconds + 0.02)
    at += note.seconds
  }
}
