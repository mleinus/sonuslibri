# Writing your own plugin

A plugin is a Swift value, compiled into the program, that answers one or more of the program's questions.
The questions are its **kinds**:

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

## Steps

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

## An example: a book tool

This plugin adds **Audiobook → Book Tools → Number Chapters**, which names a book's chapters "Chapter 1",
"Chapter 2" and so on. It has three settings under General. The full file is
`Sources/Plugins/Examples/ExamplePlugins.swift`.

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

How it works:

- `settings` declares the three settings. The app draws them, and `stored` reads what was chosen.
- `apply` gets a copy of the book, changes only the chapter names, and returns it.
- The app puts the changed book in place as one change, so Undo works by itself.

The same file has two more examples:

- **Chapter List File**, an `OutputTarget`, writes each made file's chapters into a text file beside it, and
  says which file it is at with `showStatus`.
- **My Book List**, a `BookInfoProvider`, lets Fetch Metadata search a JSON file of your own books.

## Rules

- **Send only what is needed**, with a timeout: the search words, a disc ID. Say in `about`
  what is sent where.
- **Don't block**: the work is `async` and runs off the main thread. Plugins don't open
  windows; the program shows their settings, results and errors. Throw an error with a
  message ready to show.
- **Say what takes a while**: `showStatus("Sending part 3 of 8", fraction: 0.37)` shows in the status
  display. See [Showing progress](README.md#showing-progress).
- **Settings belong to the plugin**: declare them, don't add them to the program's own.

Every kind's interface is in the [plugin reference](README.md).
