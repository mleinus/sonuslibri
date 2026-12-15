# SonusLibri

Turns audiobook CDs and audio files into chaptered `.m4b` audiobooks: a Mac app, and a Linux
server in Docker used from a web browser ([user guide](docs/guide/README.md),
[installing on Unraid or Docker](docs/setup-docker.md)).

## The name

**SonusLibri** (Latin). Roots: *sonus* (sound) + *libri* (books).

*Sonus* is "sound" and *libri* is "of the book", so the name reads "the sound of the book".
Since *libri* is also the plural, "books", it says "the sound of books" as well. Both fit
what the app does: it gives books their voice, turning discs and loose tracks into
audiobooks. Say it SO-nus LEE-bree.

It is written SonusLibri, the capital L showing where the two words meet, and `sonuslibri`
where a name has to be lower case (a command, a folder, a container image). The app was
called Audiobook Maker before; what it kept under that name (settings, the library's hidden
folder, a saved sign-in) moves to the new name the first time SonusLibri opens.

- **A library folder**, kept like iTunes keeps music (Author / Title / CD n), each book's details
  in a `book.json` beside its audio.
- **CD import**: discs of a set in any order, the next one starting by itself, discs named from
  MusicBrainz and CDDB servers, books from catalogues (AudioSilo, Audible, Apple Books, Open
  Library, and Finnish libraries and bookshop as an add-on), AccurateRip and CUETools checks,
  careful reading for scratched discs, and rips that continue where they stopped after quitting.
- **Covers** from every cover plugin, or a picture of your own, scaled to a largest size.
- **Plugins** for disc readers, rip checks, disc and book lookups, covers, audio sources, output
  targets and book tools ([docs/plugins](docs/plugins/README.md)).

The Mac app requires macOS 26 on Apple silicon. The Linux server runs in Docker on Intel/AMD
(x86-64) computers, Unraid included.

## Getting the Mac app

Download `SonusLibri.zip` from the latest release, unzip it and move SonusLibri to
Applications.

**The app is not signed by Apple.** macOS will say it can't check SonusLibri for malicious
software and won't open it at first. To open it once:

1. Double-click SonusLibri and close the warning.
2. Open **System Settings → Privacy & Security**, scroll down to the line about SonusLibri
   and click **Open Anyway**.
3. Confirm with your password or Touch ID.

After that it opens like any other app. If you would rather not, build it yourself from the
source (below).

## Building and testing

```sh
make app          # builds Build/SonusLibri.app
make release      # the app to hand out, Build/SonusLibri.zip, without this computer's paths
make test         # checks the core uses Foundation only, then runs the app's --self-test
make test-linux   # Core tests in Swift 6.2's Linux image (needs Apple's `container` tool)
```

The same Linux tests run on GitHub Actions for every push to master and every pull request
(`.github/workflows/tests.yml`).

## Documents

- [docs/guide](docs/guide/README.md): the user guide, Mac and web page
- [docs/setup-docker.md](docs/setup-docker.md): installing on Unraid or Docker
- [CHANGELOG.md](CHANGELOG.md): what the app does, for people using it
- [docs/plugins](docs/plugins/README.md): writing a plugin

## Your own books

SonusLibri is meant for discs and files you have bought or may otherwise copy for yourself.
What you may copy differs from country to country, so check the rules where you live.

## License

SonusLibri is under the [MIT License](LICENSE). The software by others inside it, and its
licenses, are listed in [THIRD-PARTY-NOTICES.md](THIRD-PARTY-NOTICES.md).
