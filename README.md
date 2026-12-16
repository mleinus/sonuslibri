<p align="center">
  <img src="docs/icon.png" width="128" height="128" alt="SonusLibri's icon">
</p>

<h1 align="center">SonusLibri</h1>

<p align="center">
  Turns audiobook CDs and audio files into proper <code>.m4b</code> audiobooks:<br>
  with chapters, cover art and the book's details.
</p>

<p align="center">
  <a href="#download-and-install">Download</a> ·
  <a href="docs/guide/README.md">User guide</a> ·
  <a href="docs/setup-docker.md">Unraid and Docker</a> ·
  <a href="CHANGELOG.md">What's new</a>
</p>

![The library on the Mac](docs/guide/images/mac-library.png)

SonusLibri rips the discs, detects the chapters and places them where they belong.
It comes as a **Mac app** and as a **Docker image** that you use from a web browser.

The name is Latin: *sonus*, sound, and *libri*, of the book.

## What it does

- **Finds the chapters by listening.** Uses speech recognition models to detect chapters on your own Mac or server.
  Supports multiple languages, but the speech models hear some languages better than others, so
  your mileage may vary.
- **Rips whole CD sets into one book.** Discs go in in any order. Each one is recognised,
  ripped and ejected, and the next starts by itself when you put it in. Chapters are detected
  while the next disc is being read.
- **Uses a CD drive in another computer.** If your Mac has no drive, the Mac app can rip with
  the one in your Docker server and bring the book over, or leave it in the server's library.
- **Checks that a disc was read right.** Each rip is compared with other people's rips of the
  same disc in AccurateRip and the CUETools database. Doubtful spots are read again, small
  errors can be repaired, and a short report says which tracks to listen to.
- **Recognises the book.** Title, author, reader, series, description and cover come from
  AudioSilo, Audible, Apple Books, Open Library, Finna and others. When no database knows a
  disc, SonusLibri listens to how it begins.
- **Works on audio files too.** Add MP3, M4A, FLAC or other files and they go through the same
  steps: recognise the book, find its chapters, review, create.
- **Makes the audiobook the way you want it.** Keep the sound as it is or choose a quality,
  even out the volume between discs, and split a very long book into parts.
- **Sends it to Audiobookshelf**, or on the Mac to Apple Books, when it is ready.
- **Can be extended.** Disc readers, rip checks, catalogues, covers and more are
  [plugins](docs/plugins/README.md), and you can write your own.

Missing your language or a book catalogue from your country?
[Open an issue](https://github.com/mleinus/sonuslibri/issues/new) and tell us which.

The Docker version, in a browser:

![The library on the server's web page](docs/guide/images/web-library.png)

## Download and install

### Mac

Needs macOS 26 on a Mac with Apple silicon.

1. Download `SonusLibri.zip` from the [latest release](https://github.com/mleinus/sonuslibri/releases), unzip it and move
   SonusLibri to Applications.
2. Open it. The app isn't signed by Apple, so macOS says it can't check it for malicious
   software. Close the warning.
3. Open **System Settings → Privacy & Security**, scroll down to the line about SonusLibri,
   click **Open Anyway** and confirm. This is needed once for each version you download.

If you would rather not do that, [build it yourself](#build-it-yourself).

### Unraid or Docker

Needs an Intel/AMD (x86-64) computer that runs Docker. A CD drive in it is optional. The
[installation guide](docs/setup-docker.md) goes through Unraid, plain Docker and Docker
Compose step by step.

## Build it yourself

```sh
make app          # builds Build/SonusLibri.app
make test         # builds the app and runs its self-test
make image        # builds the Docker image (needs Apple's `container` tool)
make test-linux   # runs the tests in Swift's Linux image (needs `container` too)
```

## License

[MIT](LICENSE). The software by others inside it, and its licenses, are listed in
[THIRD-PARTY-NOTICES.md](THIRD-PARTY-NOTICES.md).
