# What SonusLibri uses

## On the Mac: Apple's own frameworks, and whisper.cpp

The Mac app uses what comes with macOS, and one framework inside the app: **whisper.cpp**
(release b5907, as its makers build it for Apple's systems), for the Whisper models chosen in [Settings → AI Models](settings.md#ai-models-mac).
It is heard with the Mac's graphics processor. Nothing else is installed with the app.

| Framework | Used for |
|---|---|
| **SwiftUI**, **AppKit** | The windows, menus, sheets and the menu bar disc of the drive watcher |
| **AVFoundation**, **AudioToolbox** | Reading, playing and encoding audio (AAC, HE-AAC, Apple Lossless), and writing the made `.m4b` files |
| **Speech** | Hearing chapter headings and a book's title and reader (the speech models macOS downloads for each language) |
| **NaturalLanguage** | Telling which language a book's description or heard words are in |
| **IOKit** | Knowing when a CD drive is connected or swapped, and the Careful CD Reader's own reads from the disc. The macOS CD Reader reads discs as macOS mounts them |
| **ImageIO** | Reading, scaling and writing covers and chapter pictures |
| **Accelerate** | Fast sound arithmetic while levelling the volume |
| **UserNotifications** | [Notifications](settings.md#notifications) |
| **Security** | Keeping tokens and keys in the Keychain |
| **Network** | The drive watcher's settings page on `127.0.0.1` |
| **UniformTypeIdentifiers** | Knowing audio, playlist and picture files by their type |
| **Observation**, **Synchronization** | Swift's own: keeping the windows up to date, and safe sharing between threads |

## On Linux: inside the Docker image

| Package | Version | Used for |
|---|---|---|
| **Debian** | trixie (slim) | The image's base |
| **FFmpeg** (`ffmpeg`, `ffprobe`) | Debian's | Reading, encoding and measuring audio; covers and pictures |
| **whisper.cpp** (`whisper-cli`) | v1.9.6, built from source | Hearing chapter headings with a Whisper model |
| **Swift** | 6.2 | The program, built with its standard library inside it |
| **Hummingbird** | 2 (2.29.0 in the image) | The web server the page talks to |
| **swift-service-lifecycle** | 2 (2.13.0 in the image) | Starting and stopping the server cleanly |
| `libcurl`, `libxml2`, `libgomp`, `ca-certificates`, `gosu`, `tzdata` | Debian's | Network requests, whisper.cpp's threads, running as `PUID`/`PGID`, the time zone |

The image doesn't include any Whisper model: you download the one you want in Settings →
Tools, from the whisper.cpp models on Hugging Face (`huggingface.co/ggerganov/whisper.cpp`).

## The web page

The page is Svelte 5 and TypeScript, built into the program, so the server needs nothing else
to serve it, and the page loads nothing from outside the server: the catalogues' pictures are
fetched by the server and handed on. Building it needs Node.js and these development packages:

| Package | Used for |
|---|---|
| `svelte` 5 | The page's components |
| `vite`, `@sveltejs/vite-plugin-svelte` | Building the page |
| `typescript`, `svelte-check` | Checking the code |
| `vitest` | The page's tests |

## Services it asks

SonusLibri asks these services only when a feature needs them, and sends only what that
feature needs. Each is a [plugin](addons.md) that can be switched off.

| Service | Asked when | What is sent |
|---|---|---|
| **MusicBrainz** (musicbrainz.org) | A disc goes in | The disc's ID, from its table of contents |
| **gnudb** (gnudb.org), **freedb** (dbpoweramp.com) | A disc goes in and MusicBrainz doesn't know it | The disc's ID |
| **AccurateRip** (accuraterip.com) | After each ripped disc; when a drive is first seen, to look up its read offset | The disc's ID. Nothing for the offset: the list of drives is read |
| **CUETools database** (db.cuetools.net) | After each ripped disc; for a repair | The disc's table of contents |
| **AudioSilo** (audiosilo.app) | Fetch Metadata, Fetch Chapters, Choose Cover, a book being prepared | The search words, the book picked |
| **Audible** (unofficial) | The same | The search words, the book picked |
| **Apple Books** (itunes.apple.com) | Fetch Metadata, Choose Cover | The search words |
| **Open Library** (openlibrary.org) | Fetch Metadata, Choose Cover | The search words, an ISBN |
| **Finna** (finna.fi) | Fetch Metadata, Choose Cover, a disc's CD set | The search words |
| **Hugging Face** (huggingface.co) | You download a Whisper model (Settings → AI Models on the Mac, Tools on Linux) | The model's name |
| Your **Audiobookshelf**, **Plex**, **Jellyfin** | A book is sent there | The audiobook, its cover and details |
| Your **Speech Server** (Linux, if you set one up) | Chapters are found by listening | The sound of the book, to that server only |

**Suomalainen Kirjakauppa** gives details and covers of Finnish books.

Nothing is sent about you, and there is no account, analytics or update check. The one
exception is a greeting you type for a CDDB disc database such as gnudb, which goes to that
database only.
