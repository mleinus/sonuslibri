# What SonusLibri uses

## On the Mac: Apple's own frameworks, and whisper.cpp

The app contains one framework of its own, **whisper.cpp** (release b5907), which runs the
Whisper models on the Mac's graphics processor. The rest comes with macOS.

| Framework | Used for |
|---|---|
| **SwiftUI**, **AppKit** | Windows, menus and the drive watcher's menu bar item |
| **AVFoundation**, **AudioToolbox** | Reading, playing and encoding audio (AAC, HE-AAC, Apple Lossless), and writing the made `.m4b` files |
| **Speech** | Hearing chapter headings and a book's title and reader |
| **NaturalLanguage** | Telling which language a text is in |
| **IOKit** | Noticing CD drives, and the Careful CD Reader's reads |
| **ImageIO** | Reading, scaling and writing covers and chapter pictures |
| **Accelerate** | Levelling the volume |
| **UserNotifications** | [Notifications](settings.md#notifications) |
| **Security** | Keeping tokens and keys in the Keychain |
| **Network** | The drive watcher's settings page on `127.0.0.1` |
| **UniformTypeIdentifiers** | Recognising file types |
| **Observation**, **Synchronization** | Keeping the windows up to date, and sharing between threads |

## In Docker: inside the image

| Package | Version | Used for |
|---|---|---|
| **Debian** | trixie (slim) | The image's base |
| **FFmpeg** (`ffmpeg`, `ffprobe`) | Debian's | Reading, encoding and measuring audio; covers and pictures |
| **whisper.cpp** (`whisper-cli`) | v1.9.6, built from source | Hearing chapter headings with a Whisper model |
| **Swift** | 6.2 | The program, built with its standard library inside it |
| **Hummingbird** | 2 (2.29.0 in the image) | The web server the page talks to |
| **swift-service-lifecycle** | 2 (2.13.0 in the image) | Starting and stopping the server cleanly |
| `libcurl`, `libxml2`, `libgomp`, `ca-certificates`, `gosu`, `tzdata` | Debian's | Network requests, whisper.cpp's threads, running as `PUID`/`PGID`, the time zone |

The image contains no Whisper model. You download one in **Settings → Tools**, from Hugging Face
(`huggingface.co/ggerganov/whisper.cpp`).

## The web page

The page is built into the program and loads nothing from outside the server: the server fetches
the catalogues' pictures itself. Building the page needs Node.js and these packages:

| Package | Used for |
|---|---|
| `svelte` 5 | The page's components |
| `vite`, `@sveltejs/vite-plugin-svelte` | Building the page |
| `typescript`, `svelte-check` | Checking the code |
| `vitest` | The page's tests |

## Services it asks

There is no account and no analytics. SonusLibri contacts a service only when a feature needs it. The
catalogues and databases are [plugins](addons.md) you can switch off, and so is the
[check for a new version](settings.md#general).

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
| **Suomalainen Kirjakauppa** | Fetch Metadata, Choose Cover, a disc's CD set | The search words |
| **Hugging Face** (huggingface.co) | You download a Whisper model (Settings → AI Models on the Mac, Tools on the web page) | The model's name |
| **GitHub** (github.com) | When SonusLibri opens, then once a day, for the latest version | Nothing about you or your books |
| Your **Audiobookshelf** | A book is sent there | The audiobook, its cover and details |
| Your **Speech Server** (Docker, if you set one up) | Chapters are found by listening | The sound of the book, to that server only |

If you type a greeting for a CDDB database such as gnudb, it is sent to that database only.
