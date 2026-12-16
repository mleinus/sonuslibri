# Writing your own plugin

Plugins are Swift, compiled into the program: there is nothing to install at run time. A
plugin is a small value that says who it is and answers one or more of the program's
questions. The questions are its **kinds**:

| Kind | The program asks it… | For example |
|---|---|---|
| `BookInfoProvider` | for books matching some words, and their details | a catalogue |
| `CoverProvider` | for a book's covers | a cover site |
| `EditionFinder` | for the CD sets of a book | a library catalogue |
| `DiscInfoProvider` | what a disc is | a disc database |
| `RipChecker` | to check a ripped disc | AccurateRip |
| `DiscReader` | for the discs in the drive and their audio | a CD reader |
| `AudioSource` | for audio files to add | the Music selection |
| `OutputTarget` | to take finished audiobooks | a server, a folder, a list file |
| `BookTool` | to change a book | Number Chapters |
| `SpeechRecogniser` | for the words spoken in a file, with their times | Whisper |

### Steps

1. **Pick the kind** from the table, and read its page in the
   [plugin reference](README.md).
2. **Write the plugin** in a module of its own that depends only on `AudiobookCore` (Foundation
   only, no AppKit or SwiftUI), so it builds on the Mac and on Linux alike. A plugin that needs
   the Mac goes in `MacPlugins`.
3. **Give it its identity**: a stable `id` (a reverse domain name such as
   `com.example.feeds`; it keys its settings), a `name` and one-line `summary`, a `version`
   (`1.0.0`), and the `author`. `about` says what it sends where, and `sourceURL` where it is
   kept.
4. **Declare its settings**, if any: switches, choices, numbers or text. The program draws
   them in the tab `section` names, on the Mac and on the web page alike, and keeps their
   values. See [Settings](settings.md).
5. **Register it**: add it to `BuiltInPlugins.all` in
   `Sources/SonusLibri/App/BuiltInPlugins.swift` for the Mac app, and to
   `LinuxPlatform.plugins` in `Sources/LinuxProgram/LinuxPlatform.swift` for the Docker version.
6. **Build and test**: `make app` for the Mac, `make test-linux` for the portable modules.

### An example: a book tool

This one is in `Sources/Plugins/Examples/ExamplePlugins.swift`, built and tested with the
package (shown here with an author of its own). It adds **Audiobook → Book Tools → Number Chapters**, with three settings under
General, and its change is one step of Undo.

```swift
struct NumberChaptersTool: BookTool {
    let id = "example.number-chapters"
    let name = "Number Chapters (Example)"
    let summary = "Names the open book's chapters Chapter 1, Chapter 2 and so on."
    let version = "1.0.0"
    let author = "Jane Example"
    let section = SettingsSection.general
    let onByDefault = false
    let menuTitle = "Number Chapters"

    var settings: [PluginSetting] {
        [PluginSetting(key: "word", title: "Chapter word:", kind: .text(default: "Chapter", prompt: "Chapter")),
         PluginSetting(key: "start", title: "First number:", kind: .number(range: 0...999, step: 1, default: 1, unit: "")),
         PluginSetting(key: "pad", title: "Pad numbers with zeros (Chapter 01)", kind: .toggle(default: false))]
    }

    func apply(to book: Book) async throws -> Book {
        let word = stored.string("word").trimmingCharacters(in: .whitespaces)
        let start = Int(stored.number("start"))
        let digits = stored.bool("pad") ? String(start + book.chapters.count - 1).count : 1
        var numbered = book
        for i in numbered.chapters.indices {
            let number = String(start + i)
            let padded = String(repeating: "0", count: max(0, digits - number.count)) + number
            numbered.chapters[i].name = word.isEmpty ? padded : "\(word) \(padded)"
        }
        return numbered
    }
}
```

The other two examples are an `OutputTarget` (Chapter List File: writes each made file's
chapters into a text file beside it) and a `BookInfoProvider` (My Book List: Fetch Metadata
also searches a JSON file of books you keep yourself).

### Rules of the road

- **Send only what is needed**, with a timeout: the search words, a disc ID. Say in `about`
  what is sent where.
- **Don't block**: the work is `async` and runs off the main thread. Plugins don't open
  windows; the program shows their settings, results and errors. Throw an error with a
  message ready to show.
- **Settings belong to the plugin**: declare them, don't add them to the program's own.

The full reference, with every kind's interface: [Writing plugins](README.md). For what a plugin is to the person using it, see [Add-ons](../guide/addons.md).
