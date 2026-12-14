# Writing plugins for SonusLibri

A plugin adds one thing the app can do: read CDs another way, check rips, name discs, search a
catalogue, find a book's CD sets, bring audio in, do something with finished books, or change
a book. The app's own features are written as plugins too, so these pages describe the same
interfaces the app uses.

Plugins are compiled into the program (see [Decisions](#decisions)). Adding one is two steps:
write the plugin, and add it to the list of the program it is for:

- the Mac app: `BuiltInPlugins.all` in `Sources/SonusLibri/App/BuiltInPlugins.swift`;
- the Linux server: `LinuxPlatform.plugins` in `Sources/LinuxProgram/LinuxPlatform.swift`.

A plugin that uses only Foundation and `AudiobookCore` can be in both.

## Pages

| Page | Covers |
|---|---|
| [Settings](settings.md) | Declaring settings, where they appear, reading them |
| [CDs](cds.md) | `DiscReader`, `RipChecker`, `DiscInfoProvider` |
| [Books](books.md) | `BookInfoProvider`, `EditionFinder`, `CoverProvider` |
| [Audio in and out](audio.md) | `AudioSource`, `OutputTarget` |
| [Book tools](tools.md) | `BookTool` |
| [Speech](speech.md) | `SpeechRecogniser`; Whisper, Speech Server and Speech Command on Linux |
| [Platform](platform.md) | What Core asks of the system; porting to Linux or Windows |

Working examples of three kinds are in `Sources/Plugins/Examples/ExamplePlugins.swift`
(Number Chapters, Chapter List File, My Book List). They are teaching material, not features:
they are built and tested with the package (`CoreTests`, `make test-linux`) so they keep
matching the API, but they aren't in the app and don't show in Settings. To try one in the
app, add `ExamplePlugins` to the `SonusLibri` target's dependencies in `Package.swift` and
`+ ExamplePlugins.all` to `BuiltInPlugins.all`.

## A plugin in one screen

```swift
import Foundation
import AudiobookCore

/// Writes the chapters of each finished file into a text file beside it.
struct ChapterListFile: OutputTarget {
    let id = "com.example.chapter-list"           // stable: stores its settings and on/off
    let name = "Chapter List File"                // shown in Settings
    let summary = "Writes each finished file's chapters into a .chapters.txt beside it."
    let version = "1.0.0"                         // major.minor.patch: raise it with each release
    let author = "Jane Example"                   // who made it
    let sourceURL = URL(string: "https://github.com/jane-example/chapter-list")   // where it is kept (optional)
    let section = SettingsSection.output          // the Settings tab its settings go in
    let onByDefault = false                       // off until the person switches it on
    let formats: Set<OutputFormat> = [.m4b]       // what this kind needs (here: which files)

    var settings: [PluginSetting] {               // drawn by the app in Settings → Output
        [PluginSetting(key: "style", title: "Chapter list style:",
                       kind: .choice(options: [("simple", "00:00:00.000 Title"), ("ogm", "OGM")], default: "simple"))]
    }

    func deliver(_ files: [URL], format: OutputFormat, book: Metadata) async throws {
        let style = stored.string("style")         // the person's choice, or the default
        for file in files {
            let chapters = try await AudioProbe.probe(file).chapters
            // … write the list …
        }
    }
}
```

Then add `ChapterListFile()` to `BuiltInPlugins.all`, and to `LinuxPlatform.plugins` for the
Linux server.

## What every plugin has

`AudiobookPlugin` (in `Sources/AudiobookCore/Plugins/Plugin.swift`):

| Member | Meaning |
|---|---|
| `id` | Stable identifier. Built-ins use short names (`"finna"`); others a reverse domain name (`"com.example.feeds"`). Changing it loses the plugin's settings. |
| `name` | Shown in Settings and messages. |
| `summary` | One line under the name: what it does, in plain words. |
| `version` | Required. `major.minor.patch` ("1.2.0"); raise it with each release so whoever has the plugin can tell which one it is. Shown beside the name; the self-test checks the form. |
| `author` | Required. Who made it. The app's own plugins say `PluginAuthor.app` ("SonusLibri"); others are shown "by …" in the plugin list. |
| `about` | A longer description: what it does, what it needs, what to know first (default: the summary). Shown when the pointer rests on the plugin. Not called `description`, which in Swift is what a value prints as. |
| `sourceURL` | Where it is kept, when shared (a GitHub repository, a web page). Optional; the plugin list links to it. |
| `section` | The Settings tab its switch and settings appear in: `.general`, `.output`, `.services`, `.bookInfo` (Metadata) or `.cds`. |
| `settings` | What the person can set (default: nothing). See [Settings](settings.md). |
| `onByDefault` | Whether it is on before the person chooses (default: `true`). |
| `stored` | Read and write the setting values (provided). |

A plugin then conforms to one or more **kinds**: each kind is one hook where the app asks
plugins for something.

| Kind | The app asks it… | When | Built-in plugins |
|---|---|---|---|
| `DiscReader` | for the discs in the drive, their table of contents, each track as audio; for the drives connected, and to say when a disc goes in or out | A disc goes in; a disc is ripped | macOS CD Reader, Careful CD Reader; CD Drive on Linux |
| `RipChecker` | to check a ripped disc | After each disc | Track Length Check, AccurateRip, CUETools Database |
| `DiscInfoProvider` | what a disc is | A disc goes in | Disc Databases |
| `BookInfoProvider` | for books matching some words, and their details | Fetch Metadata | AudioSilo, Audible, Apple Books, Open Library, Finna, Suomalainen Kirjakauppa |
| `EditionFinder` | for the CD sets of a book | A disc's book is known | Finna, Suomalainen Kirjakauppa |
| `CoverProvider` | for a book's covers | A CD set is known; Choose Cover in the side panel | AudioSilo, Audible, Apple Books, Open Library, Finna, Suomalainen Kirjakauppa |
| `AudioSource` | for audio files to add | Its menu item | Music Selection |
| `OutputTarget` | to take finished files | After creating an audiobook | Send to Books, Send to Music; Audiobookshelf, Plex, Jellyfin |
| `BookTool` | to change a book | Its menu item (Audiobook ▸ Book Tools) | — (example: Number Chapters) |
| `SpeechRecogniser` | for the words spoken in a file, with their times | Find Chapters by Listening; a disc is ripped; a book is prepared | Speech Recognition (the Mac's own) or Whisper on the Mac, chosen in Settings → AI Models; Whisper, Speech Server, Speech Command on Linux |

## Rules

- **On and off.** Each plugin has a switch in the Settings tab its `section` names, with its
  settings under it while it is on, on the Mac and on the web page alike. A plugin that is off
  is invisible to the features; its settings are kept.
- **Order.** Within a kind, plugins are used in the order of their program's list: disc
  information is asked in that order until one knows the disc; catalogues are listed in it.
- **Threads.** Plugins are `Sendable` values. Their work is `async` and runs off the main
  thread; never block it. They don't touch windows: the app shows their settings, results and
  errors. Throw an error with a message ready to show (`MessageError(message:)`).
- **Portable.** Use Foundation and `AudiobookCore` only (no AppKit, AVFoundation, SwiftUI),
  so the plugin builds wherever Core does (`make test-linux` builds and tests the portable
  modules in Linux). Plugins that need the Mac go in `MacPlugins` (like the macOS CD reader).
- **Settings belong to the plugin.** Declare them; don't add them to `AppSettings`.
- **Network.** Send only what is needed (the search words, a disc ID), with a timeout.

## Decisions

- **Compiled in, not loaded at run time**. Loading plugin bundles
  needs stable binary interfaces, matching code signatures and plugin versioning; compiling
  them in gives the same separation without that. The registry and kinds don't depend on how
  plugins arrive, so run-time loading can be added later.
- **A module per group of plugins.** Each group is a module of its own that depends only on
  `AudiobookCore`: `CDPlugins` (Disc Databases, Track Length Check, AccurateRip, careful reading's
  logic), `CataloguePlugins` (AudioSilo, Audible, Apple Books, Open Library), `FinnishPlugins` (Finna and
  Suomalainen Kirjakauppa, a regional add-on), `ServerPlugins` (Audiobookshelf, Plex, Jellyfin),
  `ExamplePlugins` (docs only, not in the app); on the Mac `MacPlugins` (macOS CD Reader, Careful
  CD Reader, Speech Recognition, Books, Music, Music Selection), and on Linux `PlatformTools`
  (CD Drive, Whisper, Speech Server, Speech Command). A new plugin can go in one of these or in
  a module of its own: add the target in `Package.swift` (the program depends on it) and the
  plugin to `BuiltInPlugins.all` or `LinuxPlatform.plugins`, or both.
