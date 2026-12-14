# Book tools

```swift
protocol BookTool: AudiobookPlugin {
    var menuTitle: String { get }
    func canApply(to book: Book) -> Bool          // default: the book has chapters
    func apply(to book: Book) async throws -> Book
}
```

Each tool that is on is an item in Audiobook ▸ Book Tools (the submenu shows when at least one
tool is on). It works on the open book, or the one selected in the library. `apply` gets a
copy of the book and returns the changed book; the app puts it in place as one change, so
Undo works. The book keeps its id whatever you return.

- `Book` holds the chapters (`chapters`, each with `name` and `files`) and details
  (`metadata`). Change what the tool is for and leave the rest.
- To work on the audio itself (find silences, level loudness), read the files with
  `AudioProbe` or decode them with the audio engine, and write new files into the book's
  folder; then point the chapters at them.
- Throw `MessageError(message:)` to show why it can't be done; the book is left as it was.

Example: `NumberChaptersTool` names chapters "Chapter 1", "Chapter 2", …, with the word, the
first number and zero padding as settings in General.
