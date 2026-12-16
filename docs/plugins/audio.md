# Audio in and out

## AudioSource: bringing audio in

```swift
protocol AudioSource: AudiobookPlugin {
    var menuTitle: String { get }
    func audioFiles() async throws -> [URL]
}
```

Each source that is on has an item in the Audiobook menu. Choosing it calls `audioFiles()`, and the files
are added as if dropped: into the open book, or as a new book.

- Return local files, in order. Download remote ones into the temporary folder first.
- Throw an error that says what to do ("Music isn't open. Open Music, select some tracks, and try
  again.").

Built in: `MusicSelectionSource`, the tracks selected in the Music app (`MacPlugins`, as it
uses Apple Events). Its menu item has ⌥⌘M, and the toolbar's Add Music button shows while it
is on.

## OutputTarget: after creating

```swift
protocol OutputTarget: AudiobookPlugin {
    var formats: Set<OutputFormat> { get }
    func deliver(_ files: [URL], format: OutputFormat, book: Metadata) async throws
    // Called by the app; by default it calls the method above. A target that writes the cover
    // beside the files implements this one too.
    func deliver(_ files: [URL], format: OutputFormat, book: Metadata, cover: Data?) async throws
}
```

Once a book's files are in their final place, each target that is on and takes the format is called with
them (one call per book, parts in order) and the book's details. Targets run one after another. An error is
shown in an alert naming the target; the files stay where they are.

Built in: Send to Books (`MacPlugins`), and the Audiobookshelf service (`HomeServerTarget` in
`ServerPlugins`, portable; Settings → Services). Audiobookshelf gets each book uploaded
(`POST /api/upload`, the files, `cover.jpg` and `metadata.json` in one form) or copied into its
folder, and is asked to scan with its key (`HomeServerAPI`). Example:
`ChapterListFile` writes `Book.chapters.txt` beside each file, reading the chapters back with
`AudioProbe.probe(file).chapters`.
