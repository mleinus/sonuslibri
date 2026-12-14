# The platform layer

`AudiobookCore` (books, planning, library, lookups, the plugin API and the portable plugins)
imports only Foundation and Swift's own modules, so it builds on macOS, Linux and Windows.
`make check-core` fails if anything else is imported.

What Core needs from the system to read and write audio is behind one protocol, installed when
the program starts (the others, added with the shared engine, are listed below):

```swift
protocol AudioEngine: Sendable {
    func probe(_ url: URL) async throws -> ProbedAudio            // length, format, tags, cover, chapters
    func write(_ job: AudioWriter, to url: URL) async throws      // an MPEG-4 file with chapters and tags
    func encodableBitRates(format: UInt32, sampleRate: Double, channels: Int) -> [Int]
    func isTrueStereo(_ url: URL, seconds: Double) async -> Bool?
    func readsAudio(extension ext: String) -> Bool
}

Platform.install(audio: MacAudioEngine())   // in the app's start-up
```

Core code reaches it through `AudioProbe.probe`, `AudioWriter.write(to:)` and
`AudioSettings.fittedToEncoder()`; plugins use those too.

| Need | Mac (`PlatformMac`) | A port would use |
|---|---|---|
| `AudioEngine` | `MacAudioEngine`: AVFoundation, AudioToolbox | FFmpeg (libavformat, libavcodec) |
| Reading CDs (`DiscReader` plugin) | `MacDiscReader` (`MacPlugins`): cddafs volumes and `.TOC.plist` | libcdio / libcdio-paranoia |
| Books and Music hand-off (`OutputTarget` plugins) | `BooksAppTarget`, `MusicAppTarget` (`MacPlugins`) | a folder, or none |
| The Music selection (`AudioSource` plugin) | `MusicSelectionSource` (`MacPlugins`): Apple Events | none |
| Removed books | the Trash | the library's `.sonuslibri/Removed` folder (built in) |
| Other files put away (`Trash.move`) | the Trash | a `.sonuslibri-removed` folder beside the file (built in) |
| Settings (`SettingsStore`) | `UserDefaultsStore` | `JSONSettingsStore` (`PlatformTools`) |
| Secrets (`SecretsStore`) | `MacSecretsStore`: the keychain | `FileSecretsStore` (`PlatformTools`) |
| Pictures (`PictureTools`) | `MacPictureTools`: ImageIO | FFmpeg |
| Sound samples (`SoundReader`) | `MacSoundReader`: AVFoundation | FFmpeg |
| The language of a text (`TextLanguage`) | `MacTextLanguage` | `PlainTextLanguage` (`PlatformTools`) |
| Speech (`SpeechRecogniser` plugin) | `MacSpeech` or `MacWhisper` (`MacPlugins`) | Whisper, a speech server |
| Sounds, notifications, questions (`FrontEnd`, in the engine) | `MacFrontEnd`: AppKit | the port's own front end |
| Disc IDs | `SHA1` in Core: no platform code | the same |

Things Core leaves to the platform's engine:

- **Tags** are neutral `Tag` values (`Sources/AudiobookCore/Platform/Tags.swift`): an iTunes atom
  or free-form name and a typed value. Atom names are AVFoundation's (`"@nam"` stands for
  `©nam`); an engine maps them to its own.
- **Format ids** are CoreAudio's four-character codes as plain numbers (`AudioFormat.aac` is
  `'aac '`), checked against CoreAudio by the self-test.
- **Pictures**: covers and chapter pictures reach Core as JPEG data; `Platform.pictures` prepares them.

A port writes its own front end (windows, Settings, file dialogs, notifications) over the engine
(`AudiobookEngine`: the library and everything done with it), Core and the plugins. Plugin logic and setting descriptions carry over; only `.custom` setting views
and the platform plugins are rewritten.

## Checking the portable part on Linux

`make test-linux` builds Core, the engine and the portable plugins in Swift's official Linux image
and runs `Tests/CoreTests` and `Tests/EngineTests` there (Swift Testing), with Apple's `container` tool
(github.com/apple/container; run `container system start` once after installing it). On a
non-Mac system `Package.swift` leaves out the Mac targets, so `swift build` and `swift test`
work there as they are. The tests install a stand-in `AudioEngine`, the way a port installs its
own.
