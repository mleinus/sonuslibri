# CD plugins

Three kinds take part in importing a CD, in this order:

1. A **`DiscReader`** lists the discs in the drive and reads a disc's table of contents.
2. **`DiscInfoProvider`s** name the disc from that table (album, artist, track names, disc n of m).
3. The disc is ripped: the reader gives each track as a file, the audio engine encodes it.
4. **`RipChecker`s** look the ripped tracks over; their problems are shown with the finished disc.

(`EditionFinder`s, which find the book's CD sets, are on the [Books](books.md) page.)

## DiscReader

```swift
protocol DiscReader: AudiobookPlugin {
    func audioDiscs() -> [AudioCD]
    func tableOfContents(of disc: AudioCD) -> DiscTOC?
    func readTrack(_ track: CDTrack, of disc: AudioCD, into folder: URL, cancel: CancelFlag?,
                   progress: @escaping @Sendable (Double) -> Void) async throws -> URL
    func driveName(of disc: AudioCD) -> String?        // default: nil
    func eject(_ disc: AudioCD) throws
    func connectedDrives() -> [String]                 // default: none
    func watchDiscs(_ changed: @escaping @Sendable (DiscChange) -> Void) -> AnyObject?   // default: never calls
}
```

- `audioDiscs()` is called when a disc mounts or unmounts, and should be quick.
- `tableOfContents(of:)`: the offsets of each track and the lead-out in CD frames (1/75 s),
  counted as the lookups count them (the first track usually at 150). nil when it can't be
  read without the audio; the app then works it out from the track lengths.
- `readTrack` reads one track into a file in `folder` and returns it: 44.1 kHz 16-bit stereo,
  the samples exactly as the drive gives them (no read-offset correction), as AIFF or WAV. The
  folder is the app's, made for the disc and removed once it is imported and checked. The audio
  engine encodes from the file and the rip checks read it, so the disc is read only once. Report
  `progress` (0…1) and stop with `WriterError.canceled` when `cancel` is set.
- `driveName` ("HL-DT-ST BD-RE EF56GH78") lets checks keep drive-specific settings, such as
  AccurateRip's read offset.
- `connectedDrives()` names the optical drives, with or without a disc (Settings → CDs lists
  them and looks up their read offsets). `watchDiscs` calls back on the main thread each time a
  disc goes in (`.appeared`, with its address when known) or comes out (`.gone`). Both are asked
  of the platform's own reader (the one the program hands to `EnginePlugins.install`), whichever
  reader is chosen for reading.
- Only one reader is used: the one chosen in Settings → CDs → Read discs with (shown when more
  than one is on; switching a reader on chooses it), else the first that is on.

Built in (module `MacPlugins`):
- `MacDiscReader` copies the track files macOS shows (cddafs), a megabyte at a time.
- `CarefulDiscReader` reads the disc's sectors itself (`/dev/rdiskN`, DKIOCCDREAD), each track
  twice, comparing a piece (26 sectors) at a time; a piece that differs is read again, after
  reading far away to empty the drive's cache, until two readings agree. When AccurateRip
  confirms the first reading the track isn't read again. Its reading logic is portable
  (`CarefulReading` in `CDPlugins`, over a `SectorReader`), so a port only supplies the sectors
  (libcdio). It is also a `RipChecker`, reporting spots that never read the same twice.

## DiscInfoProvider

```swift
protocol DiscInfoProvider: AudiobookPlugin {
    func lookUp(_ toc: DiscTOC, trying: @escaping @Sendable (String) async -> Void) async -> DiscLookupResult
}
```

- Providers are asked in order until one returns matches. Return every match you have (the
  person chooses when there are several); return none when you don't know the disc.
- Report what you asked in `attempts` (`DiscLookup.Attempt(service:outcome:)`): the CD window
  shows them when nothing is found. Call `trying("Service name")` before each service so the
  status line can say who is being asked.
- Useful in `DiscTOC`: `musicBrainzID`, `cddbID`, `tocQuery`, `trackCount`.
- Don't throw: a service that fails is an attempt with its error as the outcome.

Built in: `DiscDatabasesPlugin` (module `CDPlugins`, `Sources/Plugins/CD/`),
whose list of MusicBrainz and CDDB servers is its `.custom` setting.

## RipChecker

```swift
protocol RipChecker: AudiobookPlugin {
    func check(_ disc: RippedDisc) async -> RipReport
}
```

- Called after each disc, before the tracks as read are removed, with the table of contents,
  the drive's name, and each track read: `source` (the samples as read), and `file` and
  `duration` when the track became a file of its own (not when the disc was imported as one
  file). Every checker that is on runs.
- Checkers also run on earlier rips added from files (EAC, XLD…): then `drive` is nil and
  `corrected` is true, as their ripper already corrected the drive's read offset (use 0).
- Return `RipReport(problems:note:)`. Problems (`RipProblem(track:message:)`) are shown in one
  alert, in words the person can act on; the tracks stay in the book. The note, when there is
  something to say, joins the status line ("AccurateRip: all 18 tracks accurate").
- A checker may put tracks right. When `repairFolder` is set (a folder of the app's: never for
  earlier rips, which are someone's own files), write repaired copies of the tracks as read
  there and return them in `RipReport(repaired:)`, by track number. The app makes those tracks'
  files again from them, then runs every checker again on the disc as it now is (with no
  `repairFolder`), so the problems shown are those that remain.

Built in (module `CDPlugins`):
- `TrackLengthCheck` compares each imported file's length with the table of contents (1 second
  allowed).
- `AccurateRipCheck` computes each track's AccurateRip v1 and v2 checksums from the samples as
  read, at the drive's read offset, and compares them with accuraterip.com. The offset is the one
  remembered for the drive, else AccurateRip's list of drives, else worked out from the disc
  (every offset within ±5 sectors is tried on a middle track; each follows from the one before
  in constant time). Tested against a real disc (an audiobook's CD 1, drive offset +667).
- `CarefulDiscReader` (above) reports its unstable spots.
- `CTDBCheck` compares the whole disc's and each track's CRC with the CUETools database at
  every offset within ±5,879 frames, and repairs differing tracks from the database's parity
  (`CTDBRepair`) when `repairFolder` is set and the mended disc matches exactly.
