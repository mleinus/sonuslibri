# Writing plugins for SonusLibri

A plugin adds one thing the app can do, such as searching a catalogue, checking a rip or sending a
finished book somewhere. The app's own features use the same interfaces.

New to this? Start with [Writing your own plugin](writing-your-own.md). This page and the ones below
are the reference.

Plugins are compiled into the program (see [Decisions](#decisions)). Write the plugin, then add it to the
list of the program it is for:

- the Mac app: `BuiltInPlugins.all` in `Sources/SonusLibri/App/BuiltInPlugins.swift`;
- the Docker version: `LinuxPlatform.plugins` in `Sources/LinuxProgram/LinuxPlatform.swift`.

A plugin that uses only Foundation and `AudiobookCore` can be in both.

## Pages

| Page | Covers |
|---|---|
| [Settings](settings.md) | Declaring settings, where they appear, reading them |
| [CDs](cds.md) | `DiscReader`, `RipChecker`, `DiscInfoProvider` |
| [Books](books.md) | `BookInfoProvider`, `EditionFinder`, `CoverProvider` |
| [Audio in and out](audio.md) | `AudioSource`, `OutputTarget` |
| [Book tools](tools.md) | `BookTool` |
| [Speech](speech.md) | `SpeechRecogniser`; Whisper, Speech Server and Speech Command in Docker |
| [Platform](platform.md) | What Core asks of the system; porting to Linux or Windows |

Working examples of three kinds are in `Sources/Plugins/Examples/ExamplePlugins.swift`
(Number Chapters, Chapter List File, My Book List). They are built and tested with the package, but
aren't in the app. To try one, add `ExamplePlugins` to the `SonusLibri` target's dependencies in
`Package.swift` and `+ ExamplePlugins.all` to `BuiltInPlugins.all`.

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
Docker version.

## What every plugin has

`AudiobookPlugin` (in `Sources/AudiobookCore/Plugins/Plugin.swift`):

| Member | Meaning |
|---|---|
| `id` | Stable identifier. Built-ins use short names (`"finna"`); others a reverse domain name (`"com.example.feeds"`). Changing it loses the plugin's settings. |
| `name` | Shown in Settings and messages. |
| `summary` | One line under the name: what it does, in plain words. |
| `version` | Required. `major.minor.patch` ("1.2.0"). Raise it with each release. Shown beside the name; the self-test checks the form. |
| `author` | Required. Who made it. The app's own plugins say `PluginAuthor.app` ("SonusLibri"); others are shown "by …" in the plugin list. |
| `about` | A longer description: what it does, what it needs and what it sends where (default: the summary). Shown when the pointer rests on the plugin. |
| `sourceURL` | Where it is kept, when shared (a GitHub repository, a web page). Optional; the plugin list links to it. |
| `section` | The Settings tab its switch and settings appear in: `.general`, `.output`, `.services`, `.bookInfo` (Metadata) or `.cds`. |
| `settings` | What the person can set (default: nothing). See [Settings](settings.md). |
| `onByDefault` | Whether it is on before the person chooses (default: `true`). |
| `stored` | Read and write the setting values (provided). |

## Showing progress

A plugin whose work takes a while can say so in the [status display](../guide/library.md#the-status-display):

```swift
showStatus("Sending part 3 of 8", fraction: 0.37)   // fraction (0…1) is optional: without it, no bar
```

- The program adds the plugin's name, a puzzle icon and a stop button, on the Mac and on the web page alike.
- Call it from any thread, as often as there is news. The last text is shown, on one line of at most 120
  characters.
- The line goes when the plugin's work ends. A plugin that says nothing shows nothing.
- Stop cancels the plugin's task. Network calls and `Task.sleep` end by themselves; in a long loop, call
  `try Task.checkCancellation()`.
- Call it from the work the program asked for, or a child task of it. A `Task.detached` isn't heard.

| Kind | Where it shows |
|---|---|
| `AudioSource`, `OutputTarget`, `BookTool` | A line of its own |
| `RipChecker` | In the rip's line, after the disc's number. Without a bar |
| The others | Nowhere: the program shows its own progress for them |

## Kinds

A plugin also conforms to one or more **kinds**. Each kind is one question the app asks plugins.

| Kind | The app asks it… | When | Built-in plugins |
|---|---|---|---|
| `DiscReader` | for the discs in the drive, their table of contents, each track as audio; for the drives connected, and to say when a disc goes in or out | A disc goes in; a disc is ripped | macOS CD Reader, Careful CD Reader; CD Drive in Docker |
| `RipChecker` | to check a ripped disc | After each disc | Track Length Check, AccurateRip, CUETools Database |
| `DiscInfoProvider` | what a disc is | A disc goes in | Disc Databases |
| `BookInfoProvider` | for books matching some words, and their details | Fetch Metadata | AudioSilo, Audible, Apple Books, Open Library, Finna, Suomalainen Kirjakauppa |
| `EditionFinder` | for the CD sets of a book | A disc's book is known | Finna, Suomalainen Kirjakauppa |
| `CoverProvider` | for a book's covers | A CD set is known; Choose Cover in the side panel | AudioSilo, Audible, Apple Books, Open Library, Finna, Suomalainen Kirjakauppa |
| `AudioSource` | for audio files to add | Its menu item | Music Selection |
| `OutputTarget` | to take finished files | After creating an audiobook | Send to Books; Audiobookshelf |
| `BookTool` | to change a book | Its menu item (Audiobook ▸ Book Tools) | — (example: Number Chapters) |
| `SpeechRecogniser` | for the words spoken in a file, with their times | Find Chapters by Listening; a disc is ripped; a book is prepared | Speech Recognition (the Mac's own) or Whisper on the Mac, chosen in Settings → AI Models; Whisper, Speech Server, Speech Command in Docker |

## Rules

- **On and off.** Each plugin has a switch in the Settings tab its `section` names. A plugin that is off
  is never asked; its settings are kept.
- **Order.** Within a kind, plugins are used in the order of their program's list: disc
  information is asked in that order until one knows the disc; catalogues are listed in it.
- **Threads.** Plugins are `Sendable` values. Their work is `async` and runs off the main thread; never
  block it.
- **No windows.** The app shows a plugin's settings, results and errors. Throw an error with a message
  ready to show (`MessageError(message:)`).
- **Portable.** Use Foundation and `AudiobookCore` only (no AppKit, AVFoundation, SwiftUI),
  so the plugin builds wherever Core does (`make test-linux` builds and tests the portable
  modules in Linux). Plugins that need the Mac go in `MacPlugins` (like the macOS CD reader).
- **Settings belong to the plugin.** Declare them; don't add them to `AppSettings`.
- **Network.** Send only what is needed (the search words, a disc ID), with a timeout.

## Decisions

- **Compiled in, not loaded at run time.** Loading bundles would need stable binary interfaces, matching
  code signatures and plugin versioning. The registry and kinds don't depend on how plugins arrive, so
  this can be added later.
- **A module per group of plugins.** Each depends only on `AudiobookCore`:

| Module | Plugins |
|---|---|
| `CDPlugins` | Disc Databases, Track Length Check, AccurateRip, CUETools Database, careful reading's logic |
| `CataloguePlugins` | AudioSilo, Audible, Apple Books, Open Library |
| `FinnishPlugins` | Finna, Suomalainen Kirjakauppa |
| `ServerPlugins` | Audiobookshelf |
| `MacPlugins` (Mac) | macOS CD Reader, Careful CD Reader, Speech Recognition, Whisper, Books, Music Selection |
| `PlatformTools` (Linux) | CD Drive, Whisper, Speech Server, Speech Command |
| `ExamplePlugins` | The examples; not in the app |

A new plugin can go in one of these, or in a module of its own: add the target in `Package.swift` and make
the program depend on it.
