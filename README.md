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

- **Finds the chapters by listening.** Speech recognition on your own Mac or server detects the
  spoken chapter headings. It supports multiple languages, but works better in some
  than in others.
- **Rips whole CD sets into one book.** Insert the discs in any order. Each one is recognised,
  ripped and ejected, and the next starts by itself when you insert it.
- **Shares between computers.** A Mac without a CD drive can rip with the one in your Docker
  server, and the server can find chapters with your Mac's speech recognition.
- **Checks every rip** against AccurateRip and the CUETools database. Small errors can be
  repaired, and a short report names the tracks to listen to.
- **Recognises the book.** Details and cover come from AudioSilo, Audible, Apple Books, Open
  Library, Finna and others. When no database knows a disc, SonusLibri listens to how it begins.
- **Works with audio files too**: MP3, M4A, FLAC and others.
- **Makes the audiobook the way you want it.** Keep the sound as it is or choose a quality,
  level the volume between discs, and split long books into parts.
- **Sends it to Audiobookshelf**, or on the Mac to Apple Books.
- **Can be extended** with [plugins](docs/plugins/README.md) of your own.

Missing your language or a book catalogue from your country?
[Open an issue](https://github.com/mleinus/sonuslibri/issues/new) and tell us which.

The Docker version, in a browser:

![The library on the server's web page](docs/guide/images/web-library.png)

## Download and install

### Mac

Needs macOS 26 on a Mac with Apple silicon.

1. Download `SonusLibri.zip` from the [latest release](https://github.com/mleinus/sonuslibri/releases), unzip it and move
   SonusLibri to Applications.
2. Open it. macOS warns that it can't check the app, because it isn't signed by Apple. Close
   the warning.
3. In **System Settings → Privacy & Security**, click **Open Anyway** beside SonusLibri and
   confirm. You do this once for each version you download.

If you would rather not do that, [build it yourself](#build-it-yourself).

### Unraid or Docker

Needs a 64-bit computer that runs Docker, with an Intel, AMD or ARM processor. A CD drive is
optional. Follow the [installation guide](docs/setup-docker.md) for Unraid, plain Docker or Docker
Compose.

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
