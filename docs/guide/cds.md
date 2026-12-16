# CDs

SonusLibri rips a whole set of audiobook CDs into one book, and checks each disc against other
people's rips.

## Import CD

![Import CD on the Mac, with no disc in the drive](images/mac-importcd.png)

1. Insert an audio CD.
2. Open **Import CD** in the toolbar (on the Mac, ⇧⌘I).
3. Check the title, author and disc number that were looked up, and correct them if needed.
4. Click **Import** (on the web page, **Import Disc**).

If no database knows the disc, SonusLibri listens to its first minute for the title, author and
reader. You can type them instead without waiting.

An MP3 CD isn't an audio CD. [Add its files](adding-and-reviewing.md#add-files) instead.

On the Mac, the window has:

| Choice | What it does |
|---|---|
| **Drive** | This Mac's drive or [the server's](#a-drive-on-another-computer-mac) |
| **Disc information** | Which database answer names the disc. Choose **Don't Use Disc Information** to type it yourself |
| **Disc** *n* **of** *N* | The disc's number and the size of the set. Leave the second box empty if you don't know it; SonusLibri then can't ask for the rest |
| **Edition** | The CD set you have. It fills in the number of discs, the reader, the series and the cover |
| **Add to** | A new book, or one already in the library |
| **Find CD Sets** | Looks the title up when the disc isn't recognised |

On the Mac, **Tracks & Quality** has more:

| Choice | What it does |
|---|---|
| **Look Up Again** | Asks the disc databases again |
| The track list | Untick tracks to leave them out, or rename them |
| **Import as** | A file per track, or one file for the disc |
| **Format** | **AAC**, or **Apple Lossless** for an exact copy (about 5 MB a minute) |
| **Quality** | For AAC. **Match the Disc** keeps the disc's channels and the format of the set's other discs |

On the web page, Import CD has:

| Part | What it does |
|---|---|
| **Found as** | Which database answer names the disc. Choose **None of these** to type it yourself |
| **Goes into** | A new book, or one already in the library |
| **Edition** | The CD set you have. **Find Editions** looks the title up |
| **Re-check** | Looks at the drive and asks the databases again |
| **Start by itself when a disc goes in** | Imports each disc without a click |
| **Find chapters while importing** | Listens to each disc for chapters once it is ripped |
| **Keep an exact copy (Apple Lossless)** | Instead of AAC |
| **Import the whole disc as one file** | Instead of a file per track |
| **Imported half way** | A disc that was stopped. Insert it and choose **Continue**, or **Discard** it |

Each track is a chapter until you [find the real ones](chapters.md#find-chapters).

## Discs of a set

The discs of a set go into one book, as `CD 1`, `CD 2` and so on. Insert them in any order.

SonusLibri finds a disc's number in this order:

1. The disc databases.
2. What the reader says at the start of the disc ("*title*, disc ten"), in the book's language.
   This is heard only while [finding chapters for each disc](settings.md#cds) is on.
3. The order of the set: the first disc still missing.

When some discs are missing in between and only the order is left to go by, SonusLibri suggests that
disc and waits for you. If it is another one, click its number in the row of discs, or type it in
**Disc**. Then import.

After the first disc, the next ones rip by themselves when you insert them. Import CD asks only when
it can't tell where a disc belongs. Turn this off with **Import the next disc of a set as soon as
it's inserted** in [Settings → CDs](settings.md#cds).

If a set has fewer discs than the catalogue says, or you have lost one, choose **Stop Asking for
Discs of This Book** (Mac) or **End the Set Here** (web page).

With two drives, two discs rip at once.

![A disc being ripped: the status display at the top of the window](images/mac-ripping.png)

**Stop** throws the half-ripped disc away, since half a disc would leave a gap in the set. If
SonusLibri quits or the power goes instead, the rip goes on when you insert the disc again.

## How a disc is ripped

1. Each track is read as exact samples.
2. The samples are [checked against other people's rips](#what-the-checks-tell-you).
3. They are encoded once, as AAC or Apple Lossless. A disc added to a set gets the set's format, so
   the book can be [joined without encoding again](making-audiobooks.md#when-audio-is-encoded-again).
4. The loudness is measured, for [levelling](making-audiobooks.md#level-the-volume).
5. The disc is analysed for chapters while the next one rips.

A full disc needs about 700 MB of temporary space.

### Careful reading

Careful reading reads each track twice and reads a spot again where the two differ, until two
readings agree. Spots that never agree are reported. A track AccurateRip confirms isn't read twice,
so a disc it knows takes little longer. An unknown disc takes about twice as long.

On the Mac, discs are read once with the **macOS CD Reader**. Tracks that fail or that a check
doubts are then read again carefully by themselves. For worn or scratched discs, choose **Careful
CD Reader** under **Settings → CDs → Read discs with**.

In Docker, the **CD Drive** reader always reads carefully.

## What the checks tell you

Each disc is compared with other people's rips of it. Only the disc's table of contents is sent.

| Check | What its answer means |
|---|---|
| **AccurateRip** | "All 18 tracks accurate": your rip is exactly the same as others'. "*n* of 18 tracks accurate": the rest may have read errors. "None of the tracks match": most likely another pressing of the disc, not a bad rip. "Doesn't know this disc yet": nothing to compare with |
| **CUETools Database** | The same for the whole disc, and it knows many discs AccurateRip doesn't. Small errors are repaired from its data, but only when the repaired disc then matches other rips exactly |
| **Track Length Check** | A track came out shorter or longer than the disc says. Part of a short track may be missing |

The result shows as a light on the disc in the book panel:

| Light | What it means |
|---|---|
| Green: **Ripped without problems** | The checks found nothing |
| Yellow: **A few doubtful tracks** | Some tracks may have read errors |
| Red: **Sound missing or unreadable** | A track is missing or cut short, or over a third of the tracks differ |
| Plain: **Not checked** | The disc was ripped before checks were kept |

When something is wrong, a report names the tracks. Listen to them, or clean the disc and import it
again.

On the web page, the report has a play button for each track, and a ✓ or ✗ for each database (– when
it has no rips of the track). The chapter list marks the chapters in doubt too.

## Earlier rips

Discs you ripped earlier with EAC, XLD or dBpoweramp come in as discs if their folder has a cue
sheet or rip log. [Add the folder](adding-and-reviewing.md#add-files) like other files.

- Lossless rips (FLAC, WAV, Apple Lossless) are checked against the databases.
- MP3 and other lossy rips can't be checked.
- A disc ripped as one file is cut at its tracks.
- SonusLibri recognises the same CD if you insert it later.

## A drive on another computer (Mac)

A Mac without a CD drive can use the drive of a SonusLibri server. Enter the server's address and
token under **Settings → Services → SonusLibri Server**, and turn on **CD drive** under **Share with
other programs** on the server's page. [Sharing with a Mac](../setup-docker.md#sharing-with-a-mac) has
the steps.

Choose the server under **Drive** in Import CD, and import as usual. **Rip discs to** in Settings
chooses where the book goes:

- **The server**: the book stays in the server's library.
- **This Mac**: each disc comes over to the Mac once it is ripped. The book is taken off the server
  when the set is complete.

## The drive watcher (Mac)

**Settings → CDs → Start Drive Watcher** closes the window and rips every audio CD you insert, from
a disc in the menu bar. Use it for a pile of discs.

It can't ask you anything, so it decides by itself:

- An unknown disc is named "Unknown CD" with the date and time.
- A book with several CD sets gets no edition.
- A disc already in the library is ejected with a note.
- A disc of a set whose number it can't tell stays in the drive. Return to SonusLibri and choose the
  number in Import CD.

Its menu opens its settings page, ejects the disc, returns to SonusLibri, or quits.

## Ejecting

Each disc is ejected when its import is done. Turn off **Eject each CD when it's imported** in
[Settings → CDs](settings.md#cds) to keep it in the drive. The Mac app and the server each have
this setting, for their own drives.
