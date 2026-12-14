# SonusLibri user guide

SonusLibri turns audiobook CDs and audio files into audiobooks: one `.m4b` file (or a few,
for long books) with chapters, a cover and the book's details, ready for Apple Books,
Audiobookshelf, Plex, BookPlayer and other players.

![The library on the Mac](images/mac-library.png)

## Mac app or Linux

SonusLibri comes in two forms that share one engine:

| | Mac app | Linux (Docker) |
|---|---|---|
| Used from | its own window | a web browser, from any computer at home |
| Installed | `SonusLibri.app`, copied to Applications | [Docker or Unraid](../setup-docker.md) |
| Hears chapter headings with | the Mac's own speech recognition, or Whisper (whisper.cpp) | Whisper (whisper.cpp), with a speech model you download in Settings |
| Reads and makes audio with | macOS (AVFoundation) | FFmpeg |

Everything else works the same way, and where the two look different this guide shows both.

## From disc or files to an audiobook

1. **Bring the audio in.** [Import a CD](cds.md), or [add files](adding-and-reviewing.md).
   The audio goes into the library, where you work on it.
2. **Let it be prepared.** A book added from files is analysed in the background: its opening
   is heard to recognise the book, then the whole book for its chapters. Nothing is filled in
   until you look at it in **[Review](adding-and-reviewing.md#review)**.
3. **Put the chapters right.** [Find them by listening or from a
   catalogue](chapters.md) (on the Mac, also from pauses), and rename, join or split them.
4. **Fill in the details.** Title, author, reader, series, cover: by hand, or with
   **[Fetch Metadata](metadata.md)**.
5. **Make the audiobook.** **[Create Audiobook](making-audiobooks.md)** writes it into your
   audiobooks folder, named as Settings says, in as many files as its length needs.
6. **Send it on**, if you like: to Audiobookshelf or another [service](making-audiobooks.md#send-to-server).

The **To Do** lists in the sidebar keep track of what each book still needs (see
[The library](library.md#the-to-do-lists)).

## Pages

| Page | What it covers |
|---|---|
| [The library](library.md) | The window, the sidebar and its To Do lists, cards and the list, the book panel, the player, removing books and undo |
| [Adding books, Review and Check Library](adding-and-reviewing.md) | Adding files and made audiobooks, how added books are prepared, Review, Check Library |
| [Chapters](chapters.md) | Editing chapters, finding them by listening or from pauses, fetching them from a catalogue |
| [Metadata and covers](metadata.md) | Fetch Metadata, the catalogues, covers |
| [CDs](cds.md) | Importing discs and sets of discs, how ripping works, rip checks, a drive on another computer |
| [Making audiobooks](making-audiobooks.md) | Audiobook Options, quality, when audio is encoded again, how books are split into files and why, the queue, sending |
| [Settings](settings.md) | Every Settings tab |
| [Keyboard and right-click](shortcuts.md) | Keyboard shortcuts and context menus, Mac and web |
| [Troubleshooting](troubleshooting.md) | What the program's error messages and warnings mean, and what to do, for the Mac app and the web page |
| [Add-ons](addons.md) | Plugins: what they are and how to write your own |
| [What SonusLibri uses](software.md) | Outside packages, Apple's built-in features, and the services it asks |

Installing the Linux version: [Unraid or Docker](../setup-docker.md). Something not working: [Troubleshooting](troubleshooting.md).
