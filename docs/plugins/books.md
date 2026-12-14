# Book information plugins

## BookInfoProvider: a catalogue

```swift
protocol BookInfoProvider: AudiobookPlugin {
    var catalogue: Catalogue { get }            // default: Catalogue(name)
    var offers: Set<BookField> { get }
    func search(_ query: String) async throws -> [BookResult]
    func details(for result: BookResult) async throws -> BookResult   // default: the result as is
}
```

- **Fetch Metadata** searches every catalogue that is on and ticked under "Search in",
  all at once; results are listed in catalogue order. A catalogue that throws is reported by
  name and the others' results are kept.
- `search` gets the words the person typed. Return results with `source: catalogue.rawValue`
  and an `id` unique across catalogues (prefix it with your plugin id).
- `details` is called when the person picks a result: fill in what the list leaves out
  (description, recordings, a larger cover). Keep `search` fast and do the slow part here.
- `chapters(for:recording:)` (optional): the chapter names and times of one of the result's
  `recordings`; Fetch Metadata offers them for the book. AudioSilo and Audible have them.
- `offers` lists the details you can give; Settings → Metadata → "Take each detail from"
  offers your catalogue for those.
- `preferredFor` ranks the details you are a good source for (lower first): when the person
  hasn't chosen a catalogue for a detail, the catalogues that rank themselves for it are used in
  that order (AudioSilo ranks 0 for narrators, Apple Books 0 for covers). Default: none.
- Switching a catalogue on also ticks it under "Search in".

Built in: AudioSilo, Audible, Apple Books, Open Library (module `CataloguePlugins`), Finna,
Suomalainen Kirjakauppa (module `FinnishPlugins`). Example: `JSONFileCatalogue`
("My Book List") searches a JSON file the person keeps.

### Audible

`AudiblePlugin` (`Sources/Plugins/Catalogues/AudibleLookup.swift`) reads Audible's catalogue from
the address Audible's own apps use, without an account: `/1.0/catalog/products` for a search
(title, authors, readers, series with the book's number, release year, language, genres,
description, covers at 500 and 2400 pixels) and `/1.0/content/<Audible ID>/metadata` for a
book's chapter names and times.

- **Unofficial, so off by default** (`onByDefault = false`). Audible doesn't document the
  address or offer it to other programs, and its conditions of use (22 January 2025) leave
  collecting its listings and using data-gathering tools out of what they allow. The plugin
  asks only when the person searches or picks a book, never in the background, and its
  description in Settings says it may stop working.
- **One store per search**, chosen in Settings → Metadata ("Audible store:", the United States
  to begin with). Each store has a catalogue of its own. Audible has no Finnish store: searches
  for Finnish titles found translations only, so Finna and the bookshop remain the catalogues
  for Finnish books.
- A result's `id` holds its store and Audible ID (`audible-us-B0Q4N7XW2K`); `details` and
  `chapters` read them from it, so `BookResult` needed nothing new. An Audible book is one
  recording, added by `details` with its chapter count.
- A book is listed under every series it belongs to; the one it has a number in is taken
  ("The Tidewright Cycle", 1, not "The Ninefold"). Translators and editors listed among the
  authors ("… - translator") are left out, as are podcasts. Chapters inside parts are one
  flat list, a part and the chapter it opens with as one ("Book One: Chapter 1").

## EditionFinder: a book's CD sets

```swift
protocol EditionFinder: AudiobookPlugin {
    func findEditions(title: String, author: String) async throws -> [BookResult]                  // default: []
    func improve(_ editions: [BookResult], title: String, author: String) async -> [BookResult]   // default: as is
}
```

When a disc's book is known (from the disc information or typed), the CD import asks every
finder that is on for the book's **CD sets**, all at once, then lets each `improve` the
combined list in turn. The person picks their set when there are several; the set gives the
number of discs (so the app knows which discs are still to come), the reader, the publisher,
the year and the cover before anything is ripped.

- `findEditions`: one `BookResult` per set, with `discCount`, `playMinutes`, `narrator`,
  `edition` ("11 CDs, 13 h 41 min"), `isbn` and `coverURL` where known. Throw when the
  service can't be reached (the CD window says so); return `[]` when it has no set.
- `improve`: add what you know to sets others found (the bookshop adds its larger cover and
  description, by ISBN or title). You may also offer a result of your own when the list is
  empty.

Built in: Finna finds the sets in Finnish libraries; Suomalainen Kirjakauppa improves them.

## CoverProvider: a book's covers

```swift
protocol CoverProvider: AudiobookPlugin {
    func covers(for query: CoverQuery) async throws -> [CoverCandidate]
}
```

- `CoverQuery` has the title, the author and the ISBNs of the book's CD set when one was chosen
  (`isbns`, the set's own first). `query.fits(result)` tells whether a search result is the book
  (same title, a word of the author's name in common).
- Return a `CoverCandidate` per cover: `imageURL` (as large as you can give), `thumbnailURL`,
  `size` when you know it without fetching, `source` (your `name`) and a `note` on what it is a
  cover of ("Audiobook", "Print edition, 2008", "ISBN …"). Return none when you have none; throw
  only when you can't be reached.
- Every cover plugin that is on is asked at once (`CoverSearch.find`); the covers are fetched and
  measured from their headers. The CD import takes the best when a CD set is known (at least 500
  pixels on the short side, near square, the largest: `CoverSearch.best`); Choose Cover in the
  side panel shows them all, best first.
- A catalogue that is also a `BookInfoProvider` can search itself:
  `CoverSearch.covers(in: try await search(CoverSearch.words(query)), for: query, source: name)`.

Built in: AudioSilo, Audible and Apple Books (audiobook covers, 1200–2400 px), Open Library (by ISBN and
print editions), Finna (by ISBN, leaving out its "picture coming" placeholder), Suomalainen
Kirjakauppa (audiobook and print covers, up to 1600 px). An Amazon, Storytel or Google Books
cover plugin would be another `CoverProvider`.

