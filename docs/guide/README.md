# SonusLibri user guide

SonusLibri turns audiobook CDs and audio files into `.m4b` audiobooks with chapters, a cover and
the book's details.

![The library on the Mac](images/mac-library.png)

## Mac app or Docker

| | Mac app | Docker |
|---|---|---|
| Used from | its own window | a web browser, from any computer at home |
| Installed | `SonusLibri.app`, copied to Applications | [Docker or Unraid](../setup-docker.md) |
| Hears chapter headings with | the Mac's speech recognition, or Whisper | Whisper, with a model you download in Settings |
| Reads and makes audio with | macOS (AVFoundation) | FFmpeg |

Both share one engine. Where they differ, this guide says so.

## From disc or files to an audiobook

1. **Bring the audio in.** [Import a CD](cds.md#import-cd) or
   [add files](adding-and-reviewing.md#add-files).
2. **Wait while the book is analysed.** SonusLibri listens for the title and the chapters in the
   background.
3. **Review what was found.** Nothing is filled in until you accept it in
   [Review](adding-and-reviewing.md#review).
4. **Correct the rest.** Edit the [chapters](chapters.md#editing-chapters), and type the details
   or use [Fetch Metadata](metadata.md#fetch-metadata).
5. **[Create the audiobook](making-audiobooks.md#create-audiobook).** It is written to your
   audiobooks folder.
6. **Send it on**, if you like, to [Audiobookshelf](making-audiobooks.md#send-to-server).

The [To Do lists](library.md#the-to-do-lists) in the sidebar show what each book still needs.

## Pages

| Page | What it covers |
|---|---|
| [The library](library.md) | The window, the book panel, the player, removing books, undo |
| [Adding books, Review and Check Library](adding-and-reviewing.md) | Adding files, reviewing what was found, checking the library |
| [CDs](cds.md) | Importing discs and sets, rip checks, a drive on another computer |
| [Chapters](chapters.md) | Finding, editing, fetching and naming chapters |
| [Metadata and covers](metadata.md) | Fetch Metadata, the catalogues, covers |
| [Making audiobooks](making-audiobooks.md) | Quality, long books, the queue, sending |
| [Settings](settings.md) | Every setting |
| [Keyboard and right-click](shortcuts.md) | Shortcuts and menus |
| [Troubleshooting](troubleshooting.md) | Messages, what they mean and what to do |
| [Add-ons](addons.md) | Switching plugins on and off |
| [What SonusLibri uses](software.md) | Software inside it, and the services it asks |
