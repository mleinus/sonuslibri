# Making audiobooks

## Create Audiobook

**Create Audiobook** makes the selected books into audiobooks: `.m4b` files with the book's
chapters, cover and details. Books are made one after another in the [queue](#queue), while
you go on working. With nothing else running, the first book starts at once.

On the Mac, **Create Audiobook** is the button at the right of the toolbar, **Audiobook →
Create Audiobook** (⌘E) and the right-click menu of a book. With several books selected it
reads **Create 3 Audiobooks**. **Audiobook → Create All Not Yet Created** (⇧⌘E) makes every
book that has chapters and has never been made: the books under **Not Created Yet**.

On the web page, **Create Audiobook** is in the toolbar. With several books selected, **Create
Audiobooks** is in the details panel. **Create All Not Yet Created** is at the top of the
[Queue](#queue). The page says "in the queue to be made" and names any quality it will change.

Good to know:

- A book that is already an `.m4b` isn't made again. On the Mac, **Mark as Complete…** writes
  its details into its own files (see [Metadata](metadata.md)).
- A CD set with discs still to import asks first (Mac): **Wait for the Discs** or **Create
  Anyway**, which leaves those discs out.
- The free space is checked on each disk the books go to before anything is written, counting
  what writing really needs: each part is briefly written twice as it is finished. If there
  isn't enough, nothing is made and you are told how much is needed.
- When a book is done, the sound chosen in Settings plays. On the Mac the status display says
  "Created “The Lantern Road”: 1 file" and clicking it shows the files. On the web page, the
  made files are listed in the book's **Audiobook** section, each a link that downloads it.
- A book made with **Format** set to Music (`.m4a`) goes to the music folder, not the audiobooks
  folder.

## Audiobook Options

![Audiobook Options on the Mac](images/mac-options.png)

Each book has its own options. On the Mac, **Options…** in the book panel's **Audiobook**
section, or **Audiobook → Audiobook Options…**, opens them in a sheet; **Save** keeps them,
**Cancel** drops the changes. On the web page the choices are in the **Audiobook** section
of the book's details panel and take effect as you change them. A new book starts with the
options last chosen, except the number of parts (its length decides that) and levelling (the
setting in Settings → Output decides that).

| Option | What it chooses | Default |
|---|---|---|
| **Quality** | How the sound is encoded: see [Quality](#quality). The menu shows each quality's bit rate and sample rate | **Same as Source** |
| **Keep files as they are** (Mac) | Joins the files without encoding them again, when they allow it: see [When audio is encoded again](#when-audio-is-encoded-again). Greyed out when the files can't be joined, or when levelling | On |
| **Level the volume** (**Even out the loudness** on the web page) | Brings every disc or file to the same loudness: see [Level the volume](#level-the-volume) | Follows **Level the volume of new books** in Settings → Output (off) |
| **Format** | **Audiobook (.m4b)** or **Music (.m4a)** (on the web page, **Audio (.m4a)**) | **Audiobook (.m4b)** |
| **Encoder** (Mac) | **AAC**, or **HE-AAC** for the smallest files. Changing it turns a fixed quality into **Custom…** | **AAC** |
| **Long Books** (**Files** on the web page) | How a long book is split into files: see [Long books](#long-books) | **Split at File Ends** |
| **Parts** | How many files the book is made into: see [Long books](#long-books). Not offered for **One File per Chapter** | Automatic, by the book's length |
| **Automatic** (Mac) | Beside **Parts** once you have chosen a number: lets the book's length choose again | |
| **?** (Mac) | Next to **Long Books**: explains how the chosen style cuts the book and why a part has a longest length | |

On the Mac, under the options the sheet says what will happen, for example "Re-encoded to match
the files: 64 Kbps, Stereo, 44.1 kHz", and its **Files** line says how many files the book
becomes, how long each is, and about how large they are in all. On the web page the **Audiobook**
section shows **Length**, **Files**, **Quality** and **Size** above the options. On the Mac, when
the chosen quality would make a stereo book mono, the sheet says so; choose a Stereo quality to
keep it.

### Custom quality

Choosing **Custom…** lets you set the numbers yourself.

| Setting | What it chooses |
|---|---|
| **Data Rate** | From 16 to 320 Kbps (HE-AAC: 16 to 80 Kbps) |
| **Channels** | **Stereo** or **Mono** |
| **Sample Rate** | 11.025, 22.05, 32, 44.1 or 48 kHz |

On the Mac these are in the **Audio Options** sheet, closed with **Use** or **Cancel**. On the
web page they appear under **Quality** when **Custom…** is chosen, as **Kind** (AAC or HE-AAC),
**Bit rate (Kbps)** (8 to 512), **Channels** and **Sample rate** (22.05, 24, 32, 44.1 or 48 kHz).
The encoder can make only some bit rates for each sample rate and channel count, so a number
is moved to the nearest one it can make.

### Quality

Audiobooks are speech, which needs far less than music. The qualities are made for it:

| Quality | Encoding | For |
|---|---|---|
| **Same as Source** | The files' own quality: the most channels (at most stereo), the highest bit rate and the highest sample rate among them | Keeping what the files already are |
| **Stereo** | AAC 96 Kbps, 44.1 kHz | Books with music or effects |
| **Stereo, Smaller Files** | HE-AAC 48 Kbps, 44.1 kHz | The same, half the size |
| **Stereo, Long Books** | AAC 80 Kbps, 32 kHz | Long books in fewer files |
| **Mono** | AAC 64 Kbps, 44.1 kHz | Most audiobooks: a reader's voice |
| **Mono, Smaller Files** | HE-AAC 32 Kbps, 44.1 kHz | The same, half the size |
| **Mono, Long Books** | AAC 48 Kbps, 32 kHz | Long books in fewer files |
| **Music** | AAC 256 Kbps, 44.1 kHz | Music |
| **Custom…** | Your choice of encoder, bit rate, channels and sample rate | |

A 10-hour book is about 290 MB in Mono and about 430 MB in Stereo.

**HE-AAC** (the "Smaller Files" qualities) is made on the Mac. The Linux image's FFmpeg can't
make it. On the web page those qualities are still listed, but a book set to HE-AAC is made as
AAC at twice the bit rate, and the book's **Quality** line says so (see
[Installing](../setup-docker.md#he-aac)).

### When audio is encoded again

Encoding AAC again loses a little each time, and takes time. So a book is **joined as it is**,
without encoding, when all of these hold:

- **Keep files as they are** is on (on the web page it is always on);
- its files are all AAC (or all HE-AAC) with one format, sample rate and channel count, as
  the packets of one track must be;
- they are at the chosen quality already (within an eighth of its bit rate); with **Same as
  Source**, any such AAC files qualify;
- the volume isn't levelled.

Then making the book takes seconds or a minute, however long it is. Otherwise every file is
decoded and encoded once, at the chosen quality. MP3s, FLACs and other formats are always
encoded. CD rips are AAC at the book's quality from the start, so a book from CDs is usually
joined as it is.

### Level the volume

A set of discs is often mastered unevenly: the reader gets louder or quieter from one disc to
the next. **Level the volume** brings each disc (or each added file) to −18 LUFS when the book
is made. A disc's tracks get one change together, so its quiet and loud parts stay as they
are. Loud discs are turned down and quiet ones up, but never by more than 20 dB, and never so
far that the loudest moment passes −1 dB.

Loudness is measured as EBU R128 / ITU-R BS.1770 says, once per file: CD tracks as they are
ripped, added files when a levelled book is first made (the status says "measuring the
volume"). On the Mac the book panel shows each disc's loudness ("−21 LUFS"); resting the
pointer on a disc also shows its loudest moment. A levelled book is always encoded again,
since levelling changes the sound. The default for new books is **Level the volume of new
books** in [Settings → Output](settings.md#output).

### Long books

An audiobook is best as one file: one item in the player, one place to resume. But a file
can only be so long before some players stop playing it.

**The limits.** Each part is kept within two limits, whichever is shorter:

1. **The sample count.** An MPEG-4 file counts its sound in samples. Many Apple devices,
   older players and car stereos keep that count in a signed 32-bit number, which goes wrong
   past 2,147,483,647 samples. At 44.1 kHz that is 13 h 31 min, at 32 kHz 18 h 38 min. Parts
   are kept within it, rounded down to quarter hours: **13.5 hours at 44.1 kHz, 18.5 hours at
   32 kHz**. Quarter hours, not whole hours, so a 13-hour CD set still fits in one file. This
   is why the **Long Books** qualities use 32 kHz: their parts can be up to 18.5 hours, so a
   long book needs fewer files. Current macOS plays longer files, but phones and older
   players may not.
2. **The file size.** Parts stay under **3.9 GB**: at 4 GB, older players and FAT32 memory
   cards stop, since they count file positions in 32 bits. At audiobook bit rates this only
   matters for Music quality or other very high bit rates.

**How many parts.** When you don't choose, the book's length does:

| Book length | Parts |
|---|---|
| up to 14 hours | 1 |
| up to 25 hours | 2 |
| up to 35 hours | 3 |
| up to 50 hours | 4 |
| longer | one more for each 12.5 hours |

Never fewer than the limits need: a 14-hour book at 44.1 kHz becomes two files. **Parts**
chooses another number, down to parts of 3 hours: a 13-hour book can be up to four files, a
30-hour book up to ten, and a book under 6 hours stays one file. On the Mac it is a slider
with a stop for each number. On the web page, it is a number box from 1 to 999, and the program
still never makes fewer files than the limits need.

**Where the parts are cut.** Parts are about the same length, so no part is a short leftover:
a 16-hour book in two parts is about 8 hours each, not 13.5 and 2.5.

| Long Books | Each part ends |
|---|---|
| **Split at File Ends** | Where a file (a CD track, an added file) ends |
| **Split at Chapter Ends** | Where a chapter ends |
| **Equal Parts** | At exactly the same length; a part may start inside a chapter |
| **One File per Chapter** | Every chapter is a file of its own |

With file or chapter ends, a file or chapter is cut inside only when it is half again as long
as a part. A part that would start a few minutes before a chapter starts at the chapter
instead, as long as the parts still fit, so a player that is slow to change files doesn't start
a chapter in the wrong one. If there are too few ends to cut at, the **Files** line says so
and that **Equal Parts** can make the number chosen.

**One File per Chapter** has no **Parts** choice. A chapter too long for one file is cut into
equal pieces. The files are named after their chapter ("Chapter 3", or "Chapter 3, Part 2" for
a piece), or by the book's title and a number: that is **Name one-file-per-chapter files by**
in [Settings → General](settings.md#general).

## Where audiobooks are made

[Settings → Output](settings.md#output) chooses the folder (**Audiobooks go to**, **Music
files go to**) and how folders and files are named. By default a book in a series goes in
`Author/Series/Book 2 - Title/`, the layout audiobook servers read series from, and one in no
series in `Author/Title/`; the file is `Title.m4b`, or `Title, Part 2.m4b` for a book in
several files. On the Mac the audiobooks folder starts as the Desktop, and it can be set to
**Ask Each Time**: you then choose the folder once per kind of file, for all the books made in
one go. On Linux it is always the folder mounted as `/audiobooks`.

The **Folders** and **File Names** patterns change the names with tags:

| Tag | Is |
|---|---|
| `<author>`, `<title>`, `<narrator>` | The book's author, title and reader |
| `<series>`, `<series#>` | The series and the book's number in it |
| `<year>`, `<genre>` | The year and the genre |
| `<part>` | The part number, for a book in several files |

A `/` starts a folder. Text in `[ ]` is left out when a tag in it is empty: the standard
folders are `<author>/[<series>/][Book <series#> - ]<title>`, and the standard file name is
`<title>[, Part <part>]`. An empty field means the standard names. The example under the field
shows what a book would become, and a pattern that can't be used says why. Example: a book
"The Lantern Road" by Ada Marsh in no series becomes `Ada Marsh/The Lantern Road/The Lantern
Road.m4b`.

## After an audiobook is made

A made book stays in the library under **Audiobooks**, so it can still be sent to a server.
What happens to its working audio (the ripped CD tracks, or the library's copies of files you
added) is chosen by **Once an audiobook is made → What it was made from** in
[Settings → General](settings.md#general):

| Choice | What happens |
|---|---|
| **Ask Each Time** | You are asked after each book: **Clear Working Audio**, **Clear and Trash Added Files** (Mac) or **Clear and Remove Added Files** (web page), or **Keep Everything**. Tick **Do this every time** to make your answer the setting |
| **Keep Them** | The audio is kept, so the book can be changed and made again |
| **Clear the Working Audio** | The working audio goes to the Trash when the app quits (Undo brings it back until then). The files you added stay where they were |
| **Clear It and Trash the Added Files Too** | Also moves the files the book was added from to the Trash at once |

The default is **Ask Each Time**. If the book is set to be removed once sent (see [Send to
Server](#send-to-server)), the working audio is cleared after the upload instead.

## Queue

![The queue on the Mac](images/mac-queue.png)

**Queue** in the sidebar shows what is being made, what waits, and the books being analysed
for chapters or waiting for review. On the Mac it is also the toolbar's Queue button (its
number is how much is running or waits) and **View → Show Queue** (⌥⌘U). On the web page the
sidebar entry shows the count.

| Control | What it does |
|---|---|
| **Run** / **Pause** | **Run**: what waits is done one after another. **Pause**: the work running now finishes and nothing else starts |
| **Clear…** | Takes everything that waits out of the queue, after asking. What runs now goes on; chapters already found stay |
| ✕ | Takes one waiting item out of the queue (on the web page, only a batch of files waiting to be added) |
| **Stop** | Ends the work running now and drops what it has made so far; books waiting behind it are taken out too. A disc being ripped keeps what is ripped and continues when it is put in again |
| **Review…** | Opens the review of a book whose chapters were found |
| **Create All Not Yet Created** (web page) | Queues every book that has audio and no audiobook yet |

The order is the order you started them in. On the Mac you can drag books under **Waiting to
Be Created** to change it, except the books of the batch already being made.

On the Mac, the queue lists **Now**, **Waiting to Be Created**, **Being Analysed for Chapters**,
**Ready to Review**, **Files Waiting to Be Added** and **Discs to Continue**. On the web page, it lists **Now**,
**Waiting to Be Added**, **Waiting to Be Created**, **Finding Chapters** and **Ready to
Review**. **Now** shows the step, a bar and the time left. With several books, each is shown
with its own bar and time left, as "Book 2 of 3".

## Send to Server

Made audiobooks can go on to the server your players read from. **Settings → Services**
starts empty: **Add Service** adds **Audiobookshelf**, **Plex** or **Jellyfin**, each with only
what it needs.

| Setting | What it does |
|---|---|
| **Send books by** (Audiobookshelf) | **Uploading them** (default): needs only the address and token. **Copying them into its folder**: needs the server's library folder |
| **Address** | Where the server answers, as you open it in a browser |
| **API token** (Audiobookshelf), **Plex token**, **API key** (Jellyfin) | The server's key. On the Mac, it is kept in the Keychain. On Linux, it is kept in the server's settings folder. A saved key is never shown again, only replaced or removed |
| **Library** (Audiobookshelf, uploading) | The book library uploads go to. **Check Connection** lists them |
| **Library folder** | The folder the server reads. Plex and Jellyfin always use it; Audiobookshelf only when copying |
| **Check Connection** | Asks the server whether the address and key work, and checks the folder is there |
| **Send each new audiobook here** | The switch. It can be turned on once what the server needs is filled in |
| **Remove Service** | Stops sending there and takes it out of Settings; its address and key are kept |

Audiobookshelf gets each book as `Author/Series/Book 2 - Title`, with `cover.jpg` and a details
file; Plex and Jellyfin get `Author/Title` with `cover.jpg`, and read the rest from the book's
tags. When an address and key are set, the server is asked to scan afterwards. Sending a book
again replaces the files of the same name.

**New audiobooks** go by themselves to each server whose switch is on, one book at a time,
without a bar of their own. If a server doesn't get a book, an alert says why. **Once it is
sent** in [Settings → General](settings.md#general) chooses whether the book stays (**Keep the
Book on This Mac** (on the web page, **Keep the Book Here**)) or the book and its files go to the Trash once every server has it
(**Remove the Book and Its Files**); a book that didn't arrive stays.

**Books made earlier** can be sent. On the Mac, use **Send** in the toolbar (a menu when there are
several servers), the right-click menu (**Send to Audiobookshelf**), or **Audiobook → Send to
Server**: **Send Selected Audiobook**, **Send Audiobook Files…** (audiobook files chosen in the
Finder; their details are read from their tags, and files with the same title and author go as
one book) and **Set Up Servers…**. On the web page, **Send to Audiobookshelf** (or the server's
name) is under the made files in the book's **Audiobook** section. A book can be sent only
while its audiobook files are where they were made, and not while other work is running.

While it sends, each book has its own bar in the status display (on the web page, in the toolbar
and the [Queue](#queue)), as "Sending “The Lantern Road” to Audiobookshelf", with **Stop**.
Afterwards the status says "Sent “The Lantern Road” to Audiobookshelf".

On the Mac, **Send to Books** and **Send to Music** (Settings → Output → **After creating**, both
on by default) add each made audiobook to the Books app, and each made `.m4a` to the Music app.

## Notifications

Work that takes a while can tell you when it ends: **An audiobook is made** ("The Lantern Road
is ready", with the file names) and **Books are sent to a server**, among others. They show
only while SonusLibri isn't in front, and are switched on in
[Settings → Notifications](settings.md#notifications), together with the sounds. On the web page
the browser shows them, and must be allowed to first.
