# Speech

Hearing words in a book: what Find Chapters by Listening, the title heard at a book's start
and the language guessed from sound are built on.

## The kind: `SpeechRecogniser`

A speech recogniser turns the speech in an audio file into words with their times
(`Sources/AudiobookCore/Plugins/PluginKinds.swift`):

```swift
package protocol SpeechRecogniser: AudiobookPlugin {
    func languages() async -> [SpeechLanguage]
    func prepare(locale: Locale, name: String, progress: @escaping @Sendable (Double) -> Void) async throws
    func words(in url: URL, name: String, locale: Locale, range: (start: Double, seconds: Double)?,
               onHeard: @escaping @Sendable (Double) -> Void,
               onWords: @escaping @Sendable ([HeardWord]) -> Void) async throws -> [HeardWord]
    func wordsAlone(in url: URL, name: String, locale: Locale, from start: Double, seconds: Double) async throws -> [HeardWord]?
    var listeners: Int { get }
    func wordsInItsOwnLanguage(in url: URL, name: String, range: (start: Double, seconds: Double)) async throws -> (language: String, words: [HeardWord])?
}
```

- `languages` lists what it can hear; `installed` says whether a language can be heard now.
- `words` returns the words of a file, or of `range` within it, timed from the start of what
  was heard. `onHeard` is told how far it has got (seconds), `onWords` each batch of words.
- `wordsAlone` hears one stretch and times its words from the file's start; `nil` means the
  recogniser failed on that stretch, and the app tries it in shorter pieces.
- `wordsInItsOwnLanguage` is for a recogniser that tells languages apart by itself: it hears
  a stretch in the language it takes it to be and says which, by code ("fi"). A book's
  language is then told from one hearing of a stretch, not one in each language the
  recogniser knows. The words must still read as that language. It returns `nil` by default,
  and the stretch is heard in each language in turn. Both Whisper plugins tell the language
  (`-l auto` for whisper-cli); a model that hears English only doesn't.
- Stopping is the task being cancelled.

Everything that listens is offered only while a recogniser is on. With none, those buttons
and settings aren't shown.

The Mac app uses the system's own recogniser (`MacSpeech`), or a Whisper model chosen in
Settings → AI Models (`MacWhisper`, heard with whisper.cpp's framework inside the app).
Linux and Windows have none built in, so the program brings three plugins and the person
brings the model (`Sources/PlatformTools/Speech`). The first that is switched on and ready is
used (`SpeechPlugins.ready`).

Both Whisper plugins time each word by the model's attention (whisper.cpp's DTW times,
`-dtw` for whisper-cli), not by the times the model writes, which run a sentence's last word
on over the pause after it. Headings are found by those pauses. A model whose size isn't in
its file name is timed as it times itself. `SpeechModels` (Core) lists the known models and
the languages each hears; Settings → AI Models on the Mac shows them before a model is
downloaded.

## Whisper

Runs `whisper-cli` from [whisper.cpp](https://github.com/ggml-org/whisper.cpp) on this
computer. Nothing is sent anywhere. The Docker image includes the program; elsewhere install
whisper.cpp, or say where `whisper-cli` is in Settings.

It needs a model: a `ggml-….bin` file in the models folder (`/models` in Docker; a setting
elsewhere, or the `SONUSLIBRI_MODELS` environment variable). It is ready as soon as one is
there. Two ways to get one:

- **Get a model** in Settings lists a few known models with their sizes. Picking one fetches
  it into the folder. Nothing is fetched unless you pick it.
- Put any whisper.cpp model file in the folder yourself.

With several models in the folder, Settings lets you pick. A model whose name ends in `.en`
hears English only. Bigger models hear better and take longer; for Finnish and other smaller
languages, Large v3 Turbo (compact) is the one to start with.

In Docker, keep the folder outside the container so models survive an update:

```bash
docker run -v /path/to/models:/models …
```

## Speech Server

For a transcription server you already run, perhaps on a machine with a graphics card. Give
its address (`http://192.168.1.10:8000`); the plugin posts each stretch to
`/v1/audio/transcriptions` as a 16 kHz mono WAV and asks for `verbose_json` with word times.
A server that answers with lines only is fine: a line's words share its time evenly.

Known to speak this interface: faster-whisper-server, Speaches, LocalAI, and whisper.cpp's
own `whisper-server`. The sound of the book goes to that server and nowhere else.

## Speech Command

Off by default. For any other recogniser: you give a command, the plugin runs it for each
stretch.

- `{input}` is replaced by the sound file (16 kHz mono WAV).
- `{language}` is replaced by the language's code (`fi`).
- `{output}` is replaced by the file the subtitles are to be written to, in SRT form. A
  command that prints its subtitles needs no `{output}`.
- Without `{input}` in the command, the sound file and the language are added at the end.

Also list the codes of the languages your model hears (`fi, en, sv`).

The command is run as written, word by word, not through a shell: quotes keep words together,
but pipes and `$VARIABLES` mean nothing. For those, name a script.

An example with whisper.cpp (which writes `{output}.srt`; the plugin looks there too):

```text
whisper-cli -m /models/ggml-small.bin -l {language} -osrt -of {output} {input}
```

And a script, for a recogniser with its own way of being called:

```bash
#!/bin/sh
# hear.sh INPUT.wav LANGUAGE — prints SRT
exec my-recogniser --lang "$2" --format srt "$1"
```

with the command `/config/hear.sh`.

A line's words are timed evenly across the line, so short lines give better chapter times.
With whisper.cpp, `-ml 40 -sow` keeps lines short.

## Writing another recogniser

Conform to `SpeechRecogniser` (and to `LocalSpeech`, with `isReady`, when it needs setting
up) and add it to `SpeechPlugins.all`. `SpeechSound.with` gives you the stretch as a WAV
file; `SpeechText` reads whisper.cpp's JSON, the servers' JSON and SRT into `HeardWord`s.
The tests in `Tests/ToolsTests/SpeechPluginTests.swift` show a stand-in tool and a stand-in
server to test against.
