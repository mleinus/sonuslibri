# Making audiobooks

## Create Audiobook

Select one or more books and click **Create Audiobook** in the toolbar (on the Mac, ⌘E). SonusLibri
makes `.m4b` files with the chapters, cover and details, one book after another.

**Create All Not Yet Created** makes every book that has no audiobook yet. On the Mac, it is in the
**Audiobook** menu (⇧⌘E) and takes only books that have chapters. On the web page, it is at the top
of the [Queue](#queue).

- If there isn't enough disk space, nothing is made, and you are told how much is needed.
- A book that is already an `.m4b` isn't made again. You can
  [write its details into its own file](metadata.md#writing-details-back).
- On the Mac, a CD set that lacks discs asks whether to wait for them.

On the Mac, click the status display afterwards to show the files. On the web page, download them
from the book's **Audiobook** section.

## Audiobook Options

![Audiobook Options on the Mac](images/mac-options.png)

Each book has its own options. On the Mac, click **Options…** in the book panel. On the web page, they
are in the panel's **Audiobook** section. A new book starts with the options you chose last, except
the number of parts and levelling.

| Option | What it chooses | At first |
|---|---|---|
| **Quality** | [How the sound is encoded](#quality) | **Same as Source** |
| **Keep files as they are** (Mac) | [Joins the files without encoding](#when-audio-is-encoded-again) when they allow it | On |
| **Level the volume** (Mac) or **Even out the loudness** (web page) | [The same loudness on every disc](#level-the-volume) | Off |
| **Encoder** (Mac) | **AAC**, or **HE-AAC** for the smallest files | **AAC** |
| **Long Books** (Mac) or **Files** (web page) | [Where a long book is split](#long-books) | **Split at File Ends** |
| **Parts** | [How many files](#long-books) the book becomes | By its length |

### Quality

Speech needs far less than music:

| Quality | Encoding | For |
|---|---|---|
| **Same as Source** | The best bit rate, sample rate and channels among the files | Keeping what you have |
| **Stereo** | AAC 96 Kbps, 44.1 kHz | Books with music or effects |
| **Stereo, Smaller Files** | HE-AAC 48 Kbps, 44.1 kHz | The same, half the size |
| **Stereo, Long Books** | AAC 80 Kbps, 32 kHz | Long books in fewer files |
| **Mono** | AAC 64 Kbps, 44.1 kHz | Most audiobooks |
| **Mono, Smaller Files** | HE-AAC 32 Kbps, 44.1 kHz | The same, half the size |
| **Mono, Long Books** | AAC 48 Kbps, 32 kHz | Long books in fewer files |
| **Music** | AAC 256 Kbps, 44.1 kHz | Music |
| **Custom…** | Your own choice | |

A 10-hour book is about 290 MB in Mono and 430 MB in Stereo.

The Docker image can't make HE-AAC. It makes AAC at twice the bit rate instead, unless you
[build it with another FFmpeg](../setup-docker.md#he-aac).

With **Custom…**, a bit rate the encoder can't make is moved to the nearest one it can.

### When audio is encoded again

Encoding AAC again loses a little quality and takes time. A book is joined without encoding, in a minute
or less, when:

- its files are all AAC, or all HE-AAC, with the same sample rate and channels;
- they already have the chosen quality, or **Same as Source** is chosen;
- the volume isn't levelled.

On the Mac, **Keep files as they are** must also be on.

Other books are encoded once. MP3, FLAC and other formats always are. CD rips are AAC from the start,
so they are usually joined.

### Level the volume

The reader is often louder on one disc than on the next. Levelling brings each disc, or each added file,
to −18 LUFS. The tracks of a disc change together, so its quiet and loud parts stay as they are.

- The change is at most 20 dB, and the loudest moment stays below −1 dB.
- Loudness is measured by EBU R128 / ITU-R BS.1770.
- A levelled book is always encoded again.

**Level the volume of new books** in [Settings → Output](settings.md#output) turns it on for new books.

### Long books

One file is best: one item in the player, and one place to resume. But some players stop in files that
are too long, so SonusLibri splits long books.

| Book length | Files |
|---|---|
| up to 14 hours | 1 |
| up to 25 hours | 2 |
| up to 35 hours | 3 |
| up to 50 hours | 4 |
| longer | one more for each 12.5 hours |

**Parts** chooses another number, as long as each part is within these limits:

- **13.5 hours at 44.1 kHz, or 18.5 hours at 32 kHz.** Many Apple devices, older players and car
  stereos count samples in a signed 32-bit number, which ends at 2,147,483,647. This is why the **Long
  Books** qualities use 32 kHz. It also means that a book between 13.5 and 14 hours at 44.1 kHz becomes
  two files.
- **3.9 GB.** Older players and FAT32 cards stop at 4 GB. Only very high bit rates reach this.

On the Mac, parts can be as short as 3 hours.

The parts are about equally long. You choose where they end:

| Long Books | Each part ends |
|---|---|
| **Split at File Ends** | Where a CD track or an added file ends |
| **Split at Chapter Ends** | Where a chapter ends |
| **Equal Parts** | At exactly the same length, even inside a chapter |
| **One File per Chapter** | With each chapter |

A file or chapter is cut inside only when it is half again as long as a part. If there are too few ends
to cut at, the **Files** line says so; choose **Equal Parts** to get the number you want.

## Where audiobooks are made

[Settings → Output](settings.md#output) chooses the folder and the names. In Docker, the folder is the
one mounted as `/audiobooks`.

The standard names suit audiobook servers: `Author/Series/Book 2 - Title/Title.m4b`, or
`Author/Title/Title.m4b` for a book in no series. A book in several files gets `Title, Part 2.m4b`.

To change them, write your own patterns under **Folders** and **File names** with these tags:

| Tag | Is |
|---|---|
| `<author>`, `<title>`, `<narrator>` | The author, title and reader |
| `<series>`, `<series#>` | The series, and the book's number in it |
| `<year>`, `<genre>` | The year and the genre |
| `<part>` | The part number, in file names only |

- A `/` starts a folder, in **Folders** only.
- Text in `[ ]` is left out when a tag in it is empty.
- An empty field gives the standard names: `<author>/[<series>/][Book <series#> - ]<title>` and
  `<title>[, Part <part>]`.

## After an audiobook is made

The book stays in the library under **Audiobooks**. **What it was made from** in
[Settings → General](settings.md#general) chooses what happens to the audio it was made from: the ripped
tracks, or the library's copies of added files.

| Choice | What happens |
|---|---|
| **Ask Each Time** | You are asked after each book (at first) |
| **Keep Them** | The audio stays, so you can change the book and make it again |
| **Clear the Working Audio** | The library's audio is removed. The files you added stay |
| **Clear It and Trash the Added Files Too** | The files you added go to the Trash as well |

On the Mac, cleared audio goes to the Trash when you quit. On the web page, it is deleted after ten
minutes. Until then, Undo brings it back.

## Queue

![The queue on the Mac](images/mac-queue.png)

**Queue** in the sidebar shows what is being made, what waits, and the books being analysed.
Chapters show up under a book as they are heard.

| Control | What it does |
|---|---|
| **Pause** | Finishes what runs now and starts nothing else. **Run** goes on |
| **Stop** | Ends what runs now, and takes the books waiting behind it out. The unfinished book is dropped; finished ones stay. A stopped disc goes on when you insert it again |
| **Clear…** | Takes out everything that waits |
| ✕ | Takes out one item |

On the Mac, drag the waiting books to change their order.

## Send to Server

Add your server with **Add Service** in [Settings → Services](settings.md#services). Audiobookshelf is
supported.

- **New audiobooks** are sent by themselves while **Send each new audiobook here** is on.
- **Earlier ones** you send yourself. On the Mac, select them and click **Send** in the toolbar. On the
  web page, use **Send to Audiobookshelf** in the book's **Audiobook** section.

Audiobookshelf gets each book as `Author/Series/Book 2 - Title` with a cover and details, and is asked to
scan.

**If the server already has the book**, SonusLibri asks before it replaces it. Replacing writes over the files
of the same name there, also the cover and details, and can't be undone. Files with other names stay, so if
you have changed how the book is split into files, delete it on the server first.

**Once it is sent** in [Settings → General](settings.md#general) can remove the book when every server has
it. A book that didn't arrive always stays.

On the Mac, **Audiobook → Send to Server → Send Audiobook Files…** sends files that aren't in the library.

On the Mac, finished books are also added to the Books app. Turn this off with **Send to Books** in
[Settings → Output](settings.md#output).

## Notifications

SonusLibri can tell you when a book is made or sent, with a notification and a sound. See
[Settings → Notifications](settings.md#notifications).
