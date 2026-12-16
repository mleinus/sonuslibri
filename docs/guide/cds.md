# CDs

SonusLibri rips audiobook CDs, whole sets of them, into one book. It reads each disc, checks it
against other people's rips of the same disc, and hears it for chapter headings while the next
disc goes in.

This page follows a disc from the drive to the library: [Import CD](#import-cd), the
[discs of a set](#discs-of-a-set), [how a disc is ripped](#how-a-disc-is-ripped) and
[checked](#what-the-checks-tell-you), and the ways to bring in discs ripped
[earlier](#earlier-rips), on [another computer](#a-drive-on-another-computer-mac) or [without a
window](#the-drive-watcher-mac). What each CD setting changes is in
[CD settings](#cd-settings).

## Import CD

![Import CD on the Mac, with no disc in the drive](images/mac-importcd.png)

Put an audio CD in the drive. Import CD shows what the disc is and where it will go, and you
check it and start the import. An MP3 CD isn't an audio CD: drag its files into the library
like other audio files instead.

On the Mac, open **Import CD** with ⇧⌘I, with the disc button in the toolbar, or with
**Audiobook → Import CD…**. On the web page, choose **Import CD** in the toolbar; a badge on
it shows that a disc is in the drive.

The disc's table of contents is looked up in the disc databases (MusicBrainz and gnudb at
first) to find its name and track names. The book's CD sets are looked up in the catalogues
too: which set the disc belongs to, how many discs it has, who reads it, and a large cover.
Only the disc's table of contents and the book's title and author are sent. Every detail can
be changed before you import.

When no disc database knows the disc, the first minute of its first track is heard with the
speech recognition that [finds chapters](chapters.md), as the start of an added book's first
file is. The title, author and reader said there fill the fields that are still empty, and a
title heard looks up the book's CD sets. The drive's line says **Listening to the start of
track 1…** meanwhile; you can type or import at any time. It is left out for the next disc of
a set, for music, without a speech model, and with **Detect the title, author and reader from
the start of a book** off ([Settings → Metadata](settings.md#metadata)). A disc that says
nothing of the kind is simply typed in.

With **Import the next disc of a set as soon as it's inserted** on, the discs after the first
of a book already in the library rip by themselves, without Import CD. See
[Discs of a set](#discs-of-a-set).

On the Mac, importing closes the window; the rip and the discs still to insert show in the
status display at the top of the library window.

On the Mac, the window has these parts:

| Choice | What it does |
|---|---|
| **Drive** (**This Mac** or the server's name) | Shown only when [a drive on another computer](#a-drive-on-another-computer-mac) is set up. Chooses which drive is read |
| **Disc information** | Which answer from the disc databases names the disc. **Don't Use Disc Information** leaves the title, author and track names for you to type. The choice is remembered for this disc |
| **Title**, **Author** | The book's name and author. They are looked up and filled in; change them when a service names the disc wrongly |
| **Read by** | The reader |
| **Disc** *n* **of** *N* | The disc's number in its set and how many discs the set has. Leave the second box empty when you don't know: the program then can't ask for the rest of the set |
| **Edition** | Shown when the catalogues list CD sets of this book. Choose the one you have: it fills in the number of discs, the reader and the cover. **Don't Use Library Details** ignores them. The line under the form says when you must choose one |
| **Add to** | **New Book**, or a book already in the library. A disc of a set goes into the set's book |
| **Find CD Sets** | Shown when the disc isn't recognised. Looks the title up in the catalogues that know CD sets (Finna, at first) |
| **Eject** (the button) and **Eject when done** | Eject the disc now, or when it has been imported. The same as the setting in [CD settings](#cd-settings) |
| **Cancel**, **Import** | **Import** rips the disc into the book. It is off until the disc is worked out, and until you have chosen the set when you are asked to |

On the Mac, **Tracks & Quality** unfolds more choices:

| Choice | What it does |
|---|---|
| **Look Up Again** | Asks the disc databases again. Use it after you change a lookup service or the network was down |
| **Lookup Settings…** | Shown when no service knew the disc, with a line for each service and what it answered. Opens [Settings](settings.md#cds) |
| The track list | A tick for each track to import, its number, and its name to type over. Leave a track unticked to leave it out |
| **Import as** (**A File per Track**, **One File for the Disc**) | One file for the disc keeps the whole disc as one piece, with each track marked inside it |
| **Format** (**AAC**, **Apple Lossless**) | AAC is smaller. Apple Lossless is an exact copy of the disc, about 5 MB a minute. It starts as **Rip as Apple Lossless** is set in settings, and what you choose here is remembered for next time |
| **Quality** | For AAC only. **Match the Disc** keeps the disc's own channels and, for a disc added to a set, the format of the set's other discs. The other choices are the audiobook qualities. The line under it says whether the disc is stereo or mono, and warns when the quality you chose makes a stereo disc mono. See [Quality](making-audiobooks.md#quality) |

On the web page, Import CD is a page with a few parts:

| Part | What it does |
|---|---|
| **Import Disc** | Rips the disc. When the disc looks already imported, it asks first whether to import it again |
| **Re-check** | Has the server look at its drive again, and asks the disc databases and catalogues again about the disc in it. Shown with no disc too, for a disc the page hasn't noticed |
| **Eject** | Ejects the disc. Off while a disc is being imported |
| **End the Set Here** | Shown while a set is being imported. Stops waiting for the set's other discs |
| **Found as**, **Goes into**, **Title**, **Author**, **Read by**, **Disc** *n* **of** *N*, **Edition** | The disc's name, the author, the reader, the disc's number in its set and how many discs the set has, and the edition you have. They are looked up and filled in; change them when a service names the disc wrongly. **Found as** has **None of these** to leave the disc's name to you. **Goes into** starts at **A new book** |
| **Find Editions** | Looks the title up in the catalogues that know CD sets |
| **Start by itself when a disc goes in** | Imports each disc as soon as it is worked out, with no click. Use it for a box of discs |
| **Find chapters while importing** | The same as **Analyse each audiobook disc for chapters once it's ripped** in settings |
| **Keep an exact copy (Apple Lossless)** | An exact copy instead of AAC |
| **Import the whole disc as one file** | One file for the disc instead of one per track |
| The track table | **Import** ticks and a name for each track |
| **Imported half way** | A disc stopped by a restart or a power cut. **Continue** needs the disc in the drive; **Discard** throws away what was read and asks first |

**Stop** on a disc being imported drops the half-ripped disc, as the next sections say. Each
track becomes a chapter in the book until [Find Chapters](chapters.md#find-chapters) finds the
real ones.

## Discs of a set

A set of discs becomes one book, with the discs in it as `CD 1`, `CD 2` and so on. Discs can go
in in any order, sets in several boxes are understood, and a disc already in the library is
recognised as that disc.

Once the first disc of a set is in, the program asks for the rest. On the Mac, Import CD says
**Insert Another Disc of** the book, or which disc is next, and **Still to go** lists the
discs. A row of numbered dots shows each disc as imported, the one being read, or still to
come. On the web page, the **A set is being imported into** panel shows the same dots and
**Still to come**.

- With **Import the next disc of a set as soon as it's inserted** on, each next disc rips
  without you opening Import CD. The window comes back only when a disc needs a decision: a
  disc of another book, a disc whose number isn't known, or a set with several CD sets to
  choose from. On the Mac the switch is on the waiting screen too, as **Import each disc of
  the set as soon as it's inserted**.
- **Stop Asking for Discs of This Book** (Mac) or **End the Set Here** (web page) ends the set
  at the discs already in. Use them when the set has fewer discs than the catalogue says, or
  you have lost one.
- A disc stopped halfway by quitting the program, or by the server stopping, is listed as
  half-ripped: **Throw Away** (Mac) or **Discard** (web page) drops what was read, and putting
  the disc back goes on where it stopped.

In Docker there is no window to close: with **Import the next disc of a set as soon as it's
inserted** on, the next disc of a set already in the library rips as soon as it goes in the
server's drive. Other discs are imported from the web page.

A book keeps a light for each disc, in the book panel under **Discs**. See [What the checks tell
you](#what-the-checks-tell-you).

With two drives, a disc in each rips at the same time, into the same book or two. The status
display shows a row and a bar for each.

![A disc being ripped: the status display at the top of the window](images/mac-ripping.png)

**Stop** in the status display drops the half-ripped disc: half a disc would count as imported
and leave a gap in the set. On the Mac, with two discs ripping, it asks which: **Stop Disc 2 of** the book,
or **Stop Both**. An unreadable track is skipped and the rest of the disc still comes in.
On the Mac, quitting the program is different: it asks first, and what is ripped so far is kept for when
the disc goes back in.

## How a disc is ripped

1. **Reading.** Each track is read from the disc once, as exact samples, into a working folder
   (about 700 MB for a full disc).
2. **Checking.** The samples are compared with other people's rips. See [What the checks tell
   you](#what-the-checks-tell-you).
3. **Encoding.** The checked samples are encoded once, as AAC at the book's quality, or as
   Apple Lossless when that is chosen. A disc added to a set is ripped in the same format as
   the set's other discs, so the book can later be made without encoding again.
4. **Measuring.** Each track's loudness is measured as it is ripped, for
   [Level the Volume](making-audiobooks.md#level-the-volume).
5. **Hearing.** With **Analyse each audiobook disc for chapters once it's ripped** on, the
   disc is heard for chapter headings while the next disc goes in. When the set is complete,
   the chapters wait in [Review](adding-and-reviewing.md#review).

The working folder is removed after each disc. Reading the disc once and checking what was
read means the checks work for AAC rips too: an AAC file can't be checked afterwards, because
encoding changes the samples.

### Careful reading

Careful reading reads each track twice and compares the two, a third of a second at a time.
A piece that differs is read again until two readings agree. Pieces that never agree are kept
as read most often and reported after the disc. A track AccurateRip confirms after the first
reading isn't read again, so a disc AccurateRip knows rips about as fast as normally. An
unknown disc takes about twice as long.

- **On the Mac**, the **macOS CD Reader** is used at first and reads each track once. Choose
  **Careful CD Reader** in **Settings → CDs → Read discs with** for scratched or worn discs.
  The Careful CD Reader has three settings of its own: **Read a spot that differs up to** (2 to
  40 more times, 10 at first), **Read a track only once when AccurateRip confirms it** (on
  at first) and **Read tracks the macOS reader gets wrong again, carefully** (on at first).
- **The careful reader steps in by itself** while the macOS CD Reader reads the discs. A track
  macOS can't read is read carefully straight away. A track AccurateRip, the CUETools database
  or the length check doubts after the disc is read is read again carefully before the disc
  comes out, and the disc is checked again. The status line says "reading track 7 again,
  carefully", and the note after the disc names the tracks read again. Stop ends the reading
  again, and the tracks stay as first read. Turn **Read tracks the macOS reader gets wrong
  again, carefully** off to leave doubted tracks as they are.
- **In Docker**, the server's **CD Drive** reader always reads this way, with the same two
  settings.

## What the checks tell you

After a disc is read, the program compares it with other people's rips of the same disc. The
status line after the disc says what was found, for example "AccurateRip: all 18 tracks
accurate (4 other rips agree)". Only the disc's table of contents is sent for the lookups.

| Check | What it does and what its answer means |
|---|---|
| **AccurateRip** (accuraterip.com) | Checks each track. "All 18 tracks accurate" means other people's rips of this disc have exactly the same sound, so yours was read without errors. The number says how many rips agree. "*n* of 18 tracks accurate" means the others differ and may have read errors. "None of the tracks match" is more often another pressing of the disc than a bad rip. "AccurateRip doesn't know this disc yet" means nobody has submitted it, so nothing is proved either way. The drive's read offset is found by itself, from AccurateRip's list of drives or from the disc |
| **CUETools Database** (db.cuetools.net) | Checks the whole disc at once, and knows many discs AccurateRip doesn't. "The whole disc is accurate" is as good an answer as AccurateRip's. When the rip differs from the others only in a few places, it is **repaired** from the database's repair data, up to about half a second in each place, and only when the repaired disc then matches the other rips exactly. The status line then says which tracks were repaired and how many samples. **Repair read errors from the database** in settings turns the repair off |
| **Track Length Check** | Warns when a track came out shorter or longer than the disc says. A shorter track is a read error the drive gave up on: part of it may not have been read |

A check that can't be reached says "not checked" with the reason. It doesn't stop the import.

The result is kept with each disc as a light on its disc row in the book panel (**Discs**):

| Light | Words | What it means |
|---|---|---|
| Green | **Ripped without problems** | The checks found nothing |
| Yellow | **A few doubtful tracks** | Some tracks differ from other people's rips and may have read errors. More than a third of the disc's tracks differing counts as red |
| Red | **Sound missing or unreadable** | A track couldn't be read, or came out shorter than the disc says, or most of the tracks disagree |
| Plain disc | **Not checked** | The disc was ripped before checks were kept |

Point at a disc row to see every note, one line each, and the disc's loudness. On the Mac,
doubted tracks were already read again carefully (see [Careful reading](#careful-reading)).
For a doubtful or red disc, clean the disc and import it again, or read it with the careful
reader if it didn't read it.

When a disc's checks find something, a report comes up as its rip ends, for example "Disc 1
may have read errors". On the Mac it says the tracks in a few lines, for example "Tracks 14
and 15 don't match AccurateRip or CUETools", and what to do. On the web page each doubtful
track has a row: **▶** to listen to it there, and a box for each database of other people's
rips, a green ✓ where it matches, a red ✗ where it doesn't, and a grey – where the database
has no rips of it. A track cut short or not read at all says so in red instead.
**Show the Book** opens the book.

On the web page, the book's chapter list shows how many tracks of a disc are in doubt beside
the disc's light ("2 may have errors"), and the same mark after the name of each chapter that
holds one. Point at a mark to see what was found.

## Earlier rips

A folder ripped years ago with EAC, XLD or dBpoweramp, with its cue sheet or rip log, comes in
as a disc of the book (CD 1, CD 2… from the sheet or the folder names) instead of loose files.
Add it to the library as you add other files. It gets its identity from the table of contents,
so inserting the same CD later finds it in the library. Lossless rips (FLAC, WAV, Apple
Lossless) are checked against AccurateRip and the CUETools database from their files, and the
rip log's own verdict ("EAC log: all 18 tracks accurately ripped") shows beside the disc. A
disc ripped as one file with a cue sheet is cut at its tracks. Lossy rips (MP3 and the like)
come in as discs too, but cannot be checked.

## A drive on another computer (Mac)

A Mac without a CD drive can use a SonusLibri server's drive. In **Settings → CDs → A CD Drive
on Another Computer**, enter the server's **Address** and its **Token** (created on the
server's page, in Settings under Access). **Check Connection** tests them. **Import CD** then shows **Drive**, with **This Mac**
and the server, and the disc is ripped where the drive is.

With the server's drive chosen, the Import CD window shows the disc the server found, with the
choices **Disc information**, **Goes into**, **Title**, **Author**, **Read by** and **Disc**
*n* **of** *N*, and **Import**, **Re-check**, **Eject**, **Stop** and **Throw Away**. It
follows the rip as it runs. **Open Settings…** is offered when the server has no drive it may
use.

**Rip discs to** chooses where the book goes:

- **The server**: the disc is ripped and kept in the server's library.
- **This Mac**: the disc is ripped in the server's drive, then comes over into the Mac's
  library, disc by disc. Once every disc is in, the book is taken off the server.

Setting up the server and its token is in [Installing](../setup-docker.md#using-the-servers-cd-drive-from-a-mac).

## The drive watcher (Mac)

**Settings → CDs → Start Drive Watcher** quits the program's window and keeps it running as a
small disc in the menu bar. For every audio CD that goes in, it looks the disc up, rips it into
the library (the next disc of a set into the same book), and ejects it. It can't ask you
anything, so it decides by itself: a disc nobody knows is called "Unknown CD" with the date and
time, a book with several CD sets gets none of them, and a disc already in the library, or one
whose number is being ripped in the other drive, is ejected with a note.

Its menu has the state ("Waiting for a disc", or what it is ripping), and:

| Command | What it does |
|---|---|
| **Open Settings Page** | Opens the drive watcher's own settings page in your browser. Only this Mac can open it |
| **Eject Disc** | Ejects the disc that isn't being ripped |
| **Open SonusLibri** | Quits the drive watcher and opens the program with its window |
| **Quit Drive Watcher** | Stops watching |

The button is off while work is running; wait until it is done.

## Ejecting

A disc is ejected with the **Eject** button in Import CD (off while the disc is being
imported), or by itself when the import is done with **Eject each CD when it's imported** on
(**Eject when done** in Import CD). On the Mac, it is also ejected with **Audiobook → Eject** and
with **Eject Disc** in the drive watcher's menu.

With that setting off, the disc stays in the drive when its import is done, and you are told
to take it out: "Disc 5 is imported. Take it out and insert another disc of “*the book*”." The
Mac app and the server each have the setting: for a disc in the server's drive, it is the one
in the server's own page, in **Settings → CDs**.

## CD settings

Settings → CDs is described in [Settings](settings.md#cds). In short, what each one changes in
this page:

- **Rip as Apple Lossless**: the default for the **Format** choice in Import CD.
- **Eject each CD when it's imported**: ejects the disc when it is done.
- **Import the next disc of a set as soon as it's inserted**: see [Discs of a
  set](#discs-of-a-set).
- **Analyse each audiobook disc for chapters once it's ripped**: the hearing step of [How a
  disc is ripped](#how-a-disc-is-ripped).
- **Read discs with**, the rip checks, **Repair read errors from the database** and the disc
  databases: see [Careful reading](#careful-reading) and [What the checks tell
  you](#what-the-checks-tell-you).
- On the Mac, **A CD Drive on Another Computer** and **Start Drive Watcher**: see the two sections above.
