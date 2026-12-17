# Changelog

What changed in SonusLibri, newest first. A version reads like 1.1 (3): a fix raises only
the build in brackets, a small feature the second number, a big change the first.

## 1.10 (32)

### Fixes

- **Sending a book that Audiobookshelf already has asks before it replaces it.** Audiobookshelf 2.39
  refuses to write over a book, so sending one again ended in "error 409". Now you choose: replace it, or
  leave the one that is there. Several books are asked about at once. Books copied into the server's
  folder are asked about too; before, they were replaced without a word.
- A book made again and sent again takes the place of the one on the server. Its file could end up beside
  the old one, so the book played twice.
- When Audiobookshelf doesn't take a book, the message says why instead of giving a number.

## 1.10 (31)

### New

- **A notice at the foot of the sidebar says when there is a newer version.** On the Mac, it opens the
  download page. On the web page, it shows the command that updates Docker, ready to copy. SonusLibri
  asks GitHub once a day while it is open; turn that off in Settings → General. Versions before this
  one don't check, so update those by hand.

## 1.9 (30)

### Fixes

- On the Mac, the side panels open and close smoothly beside the cards, also with many books.

## 1.9 (29)

### New

- **The status display shows what is done for another machine.** The Mac shows the file it listens to
  for the server and how far it is; the server's page shows the disc it rips and for which Mac. While
  the program has work of its own, these are small icons beside it.
- **Plugins can show what they are doing** in the status display, with a stop button. See
  [Showing progress](docs/plugins/README.md#showing-progress).

## 1.8 (28)

### Fixes

- The Queue on the server's page lists the chapters as they are heard, as the Mac app does.

## 1.8 (27)

### New

- **The server can find chapters with your Mac's speech recognition**, which is much faster than
  Whisper without a graphics card. Turn on **Listening** in the Mac's Settings → Services and in the
  server's Settings → Access. When the Mac is away, the server listens itself or waits, as you choose.
- **Each side chooses what it shares.** A program with the server's token can use the CD drive only
  when the server shares it. A token made before this version keeps the drive; a new one starts with
  nothing shared.
- The server's page shows an icon for each Mac that shares with it.
- The Mac's settings for a SonusLibri server moved from CDs to Services.

### Fixes

- On a phone, the server's page no longer slides sideways.

## 1.7 (26)

### New

- **The toolbar shows whether your servers are there**: a book for Audiobookshelf and, on the Mac, a
  box for the SonusLibri server whose CD drive you use. Green is connected, grey is away and red needs
  a look. Click an icon to see why or to check again.

### Fixes

- A book isn't uploaded to an Audiobookshelf that is down or refuses the token. SonusLibri asks it
  first and says so at once. A long book used to be sent before the answer came.

## 1.6 (25)

### Fixes

- **A book ripped from CDs gets its series and number**, like its year and genres, when the CD set
  found for it has them. They were left out.
- **A reader or author heard correctly keeps their name.** A like-sounding name from another book, or
  another edition's reader, could replace it. Now the name heard stays, unless the catalogue has nearly
  the same name for this book, or a name seen before differs by a letter or so.

## 1.6 (24)

### Fixes

- **Find Chapters listens to the whole book again after you choose another speech model.** It went on
  from where the old model had stopped, and kept what that one had heard.
- On the web page, a speech model downloaded under Settings → Tools can be chosen under Services at
  once. The page had to be reloaded first.

## 1.6 (23)

### Fixes

- **A disc of a set is recognised by what the reader says at its start**, such as "disc ten", when the
  disc databases don't give its number. Before, SonusLibri took such a disc for the first one
  missing. It is heard in the book's language, while finding chapters for each disc is on.
- When nothing says the number and discs are missing in between, SonusLibri suggests the next one in
  order and waits. If it is another disc, click its number in the row of discs in Import CD, on the
  Mac and on the web page.
- A disc that says the book's title is no longer named after another album a database took it for.

## 1.6 (22)

### New

- **The Docker image runs on 64-bit ARM computers too.** It has the same name as before: Docker takes
  the one that fits the computer.

### Fixes

- On the web page, the note about HE-AAC in Settings → Tools said the smallest audiobook sizes aren't
  offered. They are: they are made as AAC, at twice the size, and the note now says so.

## 1.6 (21)

### Changes

- **The guide is shorter and to the point.** Every page is rewritten, in the app's help too, at less
  than half its earlier length. Each thing is explained in one place and linked from the others.
- The [plugin pages](docs/plugins/README.md) say that Audible is on at first. They said it was off.

## 1.6 (20)

### Changes

- **The version you use in a browser is called the Docker version**, not the Linux server, in
  the app, the guide and the installation page. Nothing in how it works changed.

## 1.6 (19)

### New

- **Chapters are found in many more languages.** Find Chapters knew "Chapter three" in some
  thirty languages, but "Third chapter" in eleven, and past the twelfth only in English and
  Finnish. It now also knows headings such as "Rozdział pierwszy", "Třetí kapitola", "Глава
  двадцать первая", "Harmadik fejezet" and "Birinci bölüm", up to the 99th in most languages,
  more words for a part, and more names for a prologue, foreword or afterword. The
  [guide](docs/guide/chapters.md#find-chapters) lists the languages. A book in one of them
  analysed before is analysed again when you next use Find Chapters on it; English and Finnish
  ones aren't.

## 1.5 (18)

### Fixes

- **A disc left in the drive after its import is said to be done.** With **Eject each CD when
  it's imported** off, disc 5 of a set, still in the drive, was looked at again as if it were
  disc 6, and said to be "already in" the book. It now says "Disc 5 is imported. Take it out
  and insert another disc", which discs are still to go, and which setting ejects discs by
  itself.
- **Why a disc couldn't be ejected stays on the screen.** The reason was replaced a moment
  later by "This disc is already in" the book.
- **A cover is fetched from the web only.** On the Mac, a catalogue's answer naming a file of
  the computer as a book's cover would have been followed.
- **Without a password, no other network can be let in from the server's page.** **Other
  networks** in Settings → Access is locked until there is a password, like the settings that
  name programs, folders and servers. Networks added before still get in.
- **A CD whose last track is shorter than a fifteenth of a second** no longer stops the program
  when AccurateRip knows the disc.

## 1.5 (17)

### Changes

- **A short report when a disc's checks find something.** Instead of one long sentence for
  each track and each check, the report says the tracks in doubt together ("Tracks 14 and 15
  don't match AccurateRip or CUETools") and what to do, in a few lines on the Mac. On the web
  page each track in doubt has a row with **▶** to listen to it, and a box for each database
  of other people's rips: a green ✓ where it matches, a red ✗ where it doesn't, a grey – where
  it has no rips of the track. **Show the Book** opens the book.
- **Tracks in doubt are marked in the book's chapters on the web page.** The disc says how many
  ("2 may have errors") beside its light, and each chapter holding one has the same mark after
  its name. Discs ripped from now on; earlier discs keep their notes.

## 1.4 (16)

### Changes

- **SonusLibri is under the MIT License.** The app and the Docker image (in
  `/usr/share/doc/sonuslibri`) come with the license and with the notices of the software by
  others inside them: whisper.cpp, Svelte, ICU and the Swift server packages.
- **Re-check and Import Disc.** On the web page's Import CD, one **Re-check** beside
  **Import Disc** looks at the drive again and the disc up again; it replaces **Look Again**
  and **Look It Up Again**. It is also there with no disc shown. The Mac's window for a
  server's drive says **Re-check** too.

### Fixes

- **The next disc of a set doesn't keep the number of the disc taken out.** With a set being
  imported and ejecting after a rip switched off, swapping the ripped disc for one whose
  information gives no number kept the number of the disc that went, and the new disc was
  "already in" the book. It now starts from the lowest disc still missing.

## 1.4 (15)

### Fixes

- **A disc left in the drive after its rip goes into its book once.** With ejecting after a
  rip switched off, the disc was taken for a paused rip of itself as its rip ended, and ripped
  again and again from what was already done: its tracks went into the book hundreds of times,
  and stopping that rip deleted them. Happened where a disc's table is read at once, as on Linux.

## 1.4 (14)

### Fixes

- **A disc named "Book CD02." is disc 2 of "Book".** A full stop after the disc's number kept
  "CD02." in the title and the disc number unread, so the disc was offered as disc 1 and no CD
  set of the book was found.

## 1.4 (13)

### Fixes

- **A disc's start is understood as a smaller Whisper model hears Finnish.** "Lukia" counts
  as "lukija", "ääni kirja" as "äänikirja", and a title heard between commas ends before
  the word for the reader.
- **The CD sets of a title heard are looked up by the title alone.** Names are often misheard,
  so the set's author and reader, as written, come before the heard ones, which fill only
  what the set leaves empty.

## 1.4 (12)

### New

- **A disc no database knows is named by what it says.** The first minute of its first track
  is heard, and the title, author and reader said before the book begins fill the fields that
  are still empty; a title heard looks up the book's CD sets. With a Whisper model the start
  is heard once, in the language Whisper tells. The drive's line says "Listening to the start
  of track 1…" meanwhile. Not for the next disc of a set, music, or with "Detect the title,
  author and reader from the start of a book" off.

## 1.3 (11)

### Fixes

- **A disc taken out before it is imported takes its book's details with it.** Swapping a disc
  for another left the first one's title, author, reader, number of discs, CD set and cover in
  the import form, so the next disc was offered as the first one's book. Details of a set
  already being imported stay, as before.
- **On Linux, a disc swapped quickly for another is noticed.** Every disc in a drive has the
  drive's address, so discs are now also told apart by their table of contents.

## 1.3 (10)

### Fixes

- **With Whisper, a book's language is told from one hearing, not about 99.** Each stretch was
  heard once in every language the model knows, which kept the server busy for minutes a
  book. Whisper now hears a stretch once and says the language itself, and the words must
  still read as that language. The same goes for the Mac with a Whisper model chosen in
  Settings → AI Models.

## 1.3 (9)

### Fixes

- **A disc being ripped no longer shows under Discs to Continue in the Queue.** Its ✕ there
  threw away the tracks already ripped while the rip went on. Only discs that were stopped
  part-way are listed, and a disc ripping now can't be thrown away as one.
- **Opening a book whose first disc is still being ripped no longer makes the window grow**
  thousands of points tall. Its "Drag Your Audiobook Here" text was measured as if a few
  points wide.
- **Create All Not Yet Created: Wait for the Discs makes the other books.** Waiting for a CD
  set's missing discs left every book unmade, the finished ones too.
- **The Import CD window's Import button stays in reach** with Tracks & Quality open in a
  short window: the window's middle scrolls instead of hanging below the window's edge.
- **On the web page, files and folders with spaces in their names keep them.** Sent from a
  browser or picked from the server's folders, "01 Chapter One.mp3" arrived as
  "01+Chapter+One.mp3".
- **On the web page, the list view's group headings run across the row** instead of being
  squeezed into the first column.

## 1.3 (8)

### The careful reader steps in by itself

- **On the Mac, tracks the macOS CD Reader gets wrong are read again carefully**, before the
  disc comes out. A track macOS can't read is read with the Careful CD Reader straight away,
  rather than left out of the book. A track AccurateRip, the CUETools database or the length
  check doubts is read again carefully once the disc is read; its file is made again and the
  disc is checked again. Stop ends the reading again and keeps the tracks as first read.
- **The Careful CD Reader has a new setting**, **Read tracks the macOS reader gets wrong
  again, carefully**, on at first.
- **A track that still differs after careful reading** says so: "it may have read errors,
  though it was read carefully. Clean the disc and import it again." It no longer suggests
  the careful reader that already read it.

### Fixes

- **On the Linux server, a track repaired from the CUETools database is no longer lost.**
  Putting the repaired track in deleted the track's file before the new one could take its
  place, so the disc's book missed that track. The new file now replaces the old one in a
  single step, on the Mac as well.

## 1.2 (7)

### Fixes

- **The Mac app's self-test no longer fails now and then on a busy Mac.** Its check that the
  library window is never narrower than its columns read the widths the columns prefer, and
  after a slow start AppKit makes those the window's own width. It now reads only what the
  columns require. The app itself is unchanged.

## 1.2 (6)

### Fixes

- **On the web page, Copy copies the token.** Over plain http, as on a home network,
  browsers keep the clipboard from the page, so Copy only asked you to copy the token by
  hand. It now copies it the way browsers still allow there.

## 1.2 (5)

### Other programs always need the server's token

- **The Mac app needs a token from every server it reaches over the network**, with a
  password or without one. Create it on the server's page, in **Settings → Access → Other
  programs**: a server without a password now offers it too. Without a password, anyone who
  can open the page can create a new token, and the old one then stops working.
- The page itself still gets in by being opened.
- After updating, a Mac that used a server without a password needs a token from it.

### The server answers only its home network

- Addresses that begin 192.168, 10, or 172.16 to 172.31, IPv6's local addresses and the
  server's own computer get in; anyone else is turned away. **Settings → Access → Who can
  reach this server** adds another network, like a VPN's, by its address or range, and lists
  who was turned away lately, with **Approve Network** beside each.

## 1.1 (4)

### Fixes

- **On the web page, a book's cover reaches both edges of its card.** The light that falls
  on the cards from the top left made the card look wider than its cover on the left; a
  fine rim now marks the card's edge, and the cover meets it on both sides.

## 1.1 (3)

### Fixes

- **On the Mac, the side panel shows the book you click.** After a book had been opened and
  closed, the top of the panel (cover, title, checklist) and its Audiobook part could stay on
  the book shown before, while the Details below showed the clicked one. Undo and Redo now
  also select the book they change.
- The Linux server says its build too, as the Mac's About window does: 1.1 (3).

## 1.1 (preview)

### Fixes

- **Stop keeps the books already made.** Stopping a run that makes several books drops only
  the book being made; the ones finished before it stay made, and are sent on and cleared as
  made books are.
- **On the web page, cleared working audio leaves the server.** Clear the Working Audio deletes
  it ten minutes after it is cleared (Undo brings it back until then); before, it stayed on
  the server's disk.
- **`sonuslibri reset-password` works with the container running.** The page now asks again
  how it is protected; before, nobody could sign in until the container was restarted.
- The Mac app and the Linux server say the same version; the server always said 1.0.

### Only what is tested

- Only audiobooks (.m4b) are made: the Format choice, ripping a CD as music, the music folder
  and Send to Music are gone for now. A book or disc saved as music is made as an audiobook.
- Sending to Plex and Jellyfin is gone for now; Audiobookshelf stays. A Plex or Jellyfin
  service already set up is kept, but not shown or sent to.
- The Docker and Unraid setups no longer have a `/music` folder.

## 1.0 (preview)

### Help inside the app

- **Help opens beside what you are looking at**, from the user guide, with no development
  text in it. On the Mac, the **?** in the toolbar (or **Help → SonusLibri Help**, ⌘?) shows it
  in the window's side panel, and it follows you: the library, the open book, the queue, the
  Settings tab in front. Each sheet (Review, Fetch Metadata, Choose Cover, Import CD and the
  others) has a **?** that opens its part of the guide. **Help** also has **Keyboard
  Shortcuts** and **Troubleshooting**.
- On the web page, the **Help** button in the toolbar (or the **?** key) does the same in the
  side panel, and **Add Files** and **Fetch Metadata** have a **?** of their own.
- Each form shows only what is true for it: the guide marks what is the Mac's and what is the
  web page's, and both readers leave out the other's. Help can be searched, and its links move
  within it.

### AI Models on the Mac

- **Settings → AI Models**: choose what listens for chapter headings, Apple's speech
  recognition or a Whisper model, and download Whisper models from the list the Linux server
  has. Each says how many languages it hears and whether your books' languages are among them,
  before it is downloaded; **Show All** lists them. Whisper is heard on the Mac with
  whisper.cpp, inside the app; nothing is sent anywhere.
- **Whisper times each word by when the model heard it** (DTW), on the Mac and in Linux's
  whisper-cli. The times the model writes ran a sentence's last word over the pause after it,
  so headings were missed: on a Finnish book's first 50 minutes, Whisper Base found 1 of its 3
  headings before and all 3 now, as Apple's recognition does.
- Changing the recogniser no longer reuses the languages the previous one heard.

### A user guide, and installing step by step

- **docs/guide** explains the program for people using it: the library and its To Do
  lists, adding books and Review, chapters, metadata and covers, CDs (how a disc is read,
  checked and repaired), making audiobooks (when audio is encoded again, and why long books
  are split where they are), every Settings section, keyboard shortcuts and right-click menus,
  writing add-ons, and the packages, frameworks and services used. Pictures show the Mac app
  and the web page where they differ.
- **docs/setup-docker.md** is now step by step for Unraid, Docker and Docker Compose,
  with the first visit, the CD drive, speech models, a reverse proxy and updating.
- The plugin docs say where each plugin's switch is now and how the Linux server gets its
  plugins. Fetch Metadata's subtitle says a click ticks the same book only in the catalogues
  that have details the book lacks.

### Notifications for the long work

- **Settings → Notifications has a switch for each kind**: an audiobook made, a CD
  imported (in this Mac's drive or the server's), chapters found by listening, added books
  prepared, books sent to a server. All on at first; Sounds are their own group below.
- A disc ripped in the server's drive says so on this Mac, with the disc that goes in next,
  and a book brought over whole says so too. Sending ends in a notification, or in one
  naming what didn't arrive.
- macOS's answer is read again whenever SonusLibri comes to the front, so Settings stops
  saying notifications are off once they are allowed; when macOS won't let SonusLibri ask,
  its reason is shown instead.
- The web page has the same Notifications section, and This browser says whether the browser
  will show them, with Allow Notifications… to ask it. Every notice now reaches the page,
  which shows it while it isn't being looked at (before, any open page kept them back).
  Browsers show notifications only on https:// pages or on the server's own computer, which
  the page says.

### Rip with the server's drive into this Mac's library

- **Settings → CDs → A CD Drive on Another Computer has Rip discs to: This Mac, or the
  server**. With This Mac, the disc is still ripped in the server's drive, and after
  each disc its book comes over into this Mac's library: its details, chapters and discs, and
  each file as it was ripped (never converted). Later discs of a set join the same book here.
  Once the server has all the discs and isn't asking for more, the book is taken off the
  server. Books still to come over are kept, and come over while the library window is open
  even with Import CD closed. The server serves a file as it is at `/api/files/{id}/original`.

### Folders and file names by tags

- **Settings → Output names made books' folders and files by tags**: `<author>`,
  `<title>`, `<series>`, `<series#>`, `<narrator>`, `<year>`, `<genre>` and, for file names,
  `<part>`. A `/` starts a folder inside the one before; text in `[ ]` is left out when a tag
  in it is empty. The standard patterns, `<author>/[<series>/][Book <series#> - ]<title>` and
  `<title>[, Part <part>]`, name as before; whoever had switched series folders off keeps
  Author / Title. A pattern that can't be used is said under its field and not kept, an
  Add Tag menu puts tags in, and an example shows where a book would go. Only the file names
  change: a file's title inside stays the book's title (or its chapter's). The same on the web page.

### Fetch Chapters in Edit Chapters

- **Edit Chapters has Fetch Chapters…** (also in the Chapters menu on the Mac): the
  catalogues with chapter lists (AudioSilo, Audible) are searched for the book, and the book
  picked shows its recordings and their chapters beside yours, as in Fetch Metadata: both
  lists as bars on one scale, the chapters that don't line up, Compare Chapter Names (adding a
  chapter yours lacks), and Use times / Use names. Use Chapters changes only the chapters;
  Undo takes it back. The same on the web page.

### Fetch Metadata ticks only the catalogues that have what the book lacks

- **Clicking a book found** ticks it and the same book from each other catalogue that has
  something the book is missing: a detail it has nothing for, or chapters when it has only
  its files' or a disc's tracks. The others stay unticked, and the sheet says they have
  nothing the book is missing; tick one to use it anyway. A catalogue whose search answer
  leaves something out (AudioSilo's readers and chapters come with the book) is looked at
  whole and ticked if it fills a gap after all. A book that lacks nothing ticks them all, as
  before. The same on the web page.

### Settings: each feature in its own tab, Metadata, and services added as needed

- **Every feature is on until it is turned off**, the Careful CD Reader and the (unofficial)
  Audible catalogue included, and each is switched in its own tab: the catalogues in Metadata,
  the disc readers and checks in CDs, each with its own settings under its switch while it is
  on. General's list of every feature is gone.
- **Services starts empty**, with an Add Service button; each service added has Remove
  Service. Removing one stops sending to it and keeps its address and token should it be
  added again. Servers already set up count as added.
- **Book Info is now Metadata**: the catalogues first (Audible's store right under Audible),
  then what is done with added books and when finding chapters, then which catalogue each
  detail is taken from. Which catalogues one search asks is chosen in Fetch Metadata.
- **CDs has no Music settings**: a music CD is still ripped as music from Import CD (on the
  Mac) or its disc's page.
- The same on the web page.

### Fetch Metadata on Linux shows what each detail would become, as on the Mac

- **The page's Fetch Metadata is the Mac's sheet**: the books found on the left with their
  covers, and on the right every detail with what each catalogue has for it ("Kirjasampo:
  Seitsemän veljestä"), the chosen description and cover, and the chapters: the book's own and
  the chosen recording's as bars on one scale, Compare Chapter Names (adding a chapter the book
  lacks), the recording, and Use times / Use names with what they will do. Clicking a book also
  ticks the same book in the other catalogues; Fill Missing Only and the catalogue menu are there.
- **The server fetches the catalogues' pictures** and hands them on made small, so the page itself
  still asks nothing of a third party.

### Chapters can be listened to under their book, and every chapter of one file plays

- **A book added from one file with its own chapter marks** (an M4B) has every chapter follow
  the file into the book's folder. Until now only the first did; the others named the place
  the file was added to, and couldn't be played until the library was opened again.
- **The web page shows a book's chapters under it, as the Mac app does**: the chapters line
  of a card (or Space) unfolds them under the card's row, in the list under the book's row,
  each with a button that listens from there and pauses it. Chapters found and waiting for a
  look are listed with their times, with Review and Don't Use beside them.
- **The web page plays a chapter cut from a longer file as its own stretch of it**, and goes on
  into the next chapter of the same file without loading it again.
- **The card under the pointer grows, as on the Mac**, instead of moving up; with reduced
  motion only its shadow deepens.

### Under the hood: one engine for the Mac app and the Linux version to come

- **Nothing changes in the Mac app.** What it does with the library (adding, preparing,
  listening, creating, sending, importing CDs) now lives in a part that also builds on Linux,
  where a web interface will sit on it. The Mac app's alerts, panels, sounds and
  notifications are the same ones, asked for through a seam.
- **Speech recognition is a plugin kind** (`SpeechRecogniser`); the Mac's own recogniser is the
  built-in one, with nothing to set.
- **A disc reader also says which drives are connected and when a disc goes in or out**, so a
  reader for another system can.
- `make test` now also checks that the Mac app links the same libraries as before and has not
  grown by more than 3%.

### Under the hood: the Linux version's tools

- **Still nothing changes in the Mac app.** None of this is inside it.
- **A `sonuslibri` program for Linux** drives the same engine from the command line: `tools`
  (what was found), `probe`, `create` (a folder becomes an audiobook), `rip` (an audio CD into
  checked WAV files) and `hear` (chapter headings by listening). The web interface will sit on
  the same parts.
- **FFmpeg does the sound and pictures there**: reading every format, AAC and Apple Lossless
  books with chapters, cover, chapter pictures and the same tags the Mac writes. `make
  compare-linux` makes one book both ways and compares the files; what differs is what two
  different encoders are expected to differ in.
- **CDs are read with the drive's own commands**, with the same careful re-reading and the
  same AccurateRip check as on the Mac. Tried on a real drive in a Linux server.
- **Speech recognition on Linux is three plugins**: Whisper on the computer (`whisper-cli`
  and a model file), a speech server, or any command that writes subtitles
  (`docs/plugins/speech.md`).
- A book made on Linux says "Linux" in its "encoded with" tag (it said "macOS").

### Under the hood: the Linux version is a server, in a Docker image

- **Still nothing changes in the Mac app.** None of this is inside it.
- **`sonuslibri serve` puts the engine behind an HTTP API**: the library, adding from
  folders named at start, preparing, listening, creating, sending, CDs, settings and setup. The
  web interface to come uses nothing else.
- **Who may use the page is chosen on the first visit**: a password, or on purpose none on a
  trusted network. Settings that make the server run a program, use a folder or contact an
  address are locked without a password. `sonuslibri reset-password` clears a forgotten one.
- **One image carries the program, FFmpeg and whisper.cpp** (`Dockerfile`, `docker-compose.yml`,
  an Unraid template in `unraid/`); speech models are fetched on request into `/models`. It
  runs as `PUID`/`PGID` and joins the group of a CD drive passed in. See `docs/setup-docker.md`.
- **HE-AAC where it can be made**: an FFmpeg without `libfdk_aac` (Debian's, so the image's)
  doesn't offer it, and a book already set to it is made as AAC at twice the bit rate, with a
  note.
- `make image`, `make run-linux` and `make try-image` build and try the image on a Mac;
  `tools/try-image.sh` uses it through the API as a person would.

### A new app icon

- **SonusLibri has a new icon**: an open book inside headphones with a glowing loop across
  it, on a dark tile. `tools/make-icon.swift` now cuts the tile out of the new picture.

### Made audiobooks keep their reader and description

- **An audiobook added back to the library has its reader, description and copyright.**
  Its file carried them all along, but only the title, author, series, genres, year and
  language were read. The reader is read from the album artist, where the app writes it
  unless set otherwise, as well as from the composer.
- **Books already added back are mended** the next time the library opens: those that are
  their own audiobook and lack a reader or a description get them from their file. Only
  empty details are filled.

### The status display goes back to the library after a while

- **"Sent 37 audiobooks to…" and the like no longer stay for good.** What was just done
  shows for twenty seconds, then the display reads "Audiobook Library" again. A note that
  offers its files in the Finder (a created audiobook) stays two minutes.

### A Send button in the toolbar

- **Once a server is set up, the toolbar has a Send button** beside Create Audiobook: it
  sends the selected books' audiobooks, one or many. With one server it sends there; with
  several it asks which. Until now sending was only in the right-click menu and the menu bar.
- **The button carries its word, "Send"**, while the window has room, as Find Chapters and
  Create Audiobook do; it is dimmed until a selected book has an audiobook to send.
- **Its tooltip says what will go where, or why nothing can**: no book selected, the book
  has no audiobook yet, or only some of the selected books have one.

### An audiobook added back no longer says its details changed

- **A made audiobook added to the library stays up to date.** Every one read "Details
  changed since it was marked complete" moments after it was added: its cover moving into
  the book's folder was counted as a change to the book. Where a book's pictures and files
  are kept is no longer part of what is compared, also when its folder is renamed.
- **Books already marked this way are put right** the next time the library opens: a book
  that holds just the details, cover and chapter names its file holds is up to date again.
  One that was really edited since still says so.

### Text that was cut short, and Settings in clearer groups

- **A card's last line always shows the book's length.** With many chapters or a long book
  it used to end in "22:26:…"; now the line gets the card's whole width, and when even that
  is too little it drops the discs, then the chapter count, before the length.
- **The player bar has its own backing**, so cards and list rows no longer show through
  its title and numbers.
- **The status display cuts a long title at its end**, not in its middle: "Importing disc 1
  from “The Lantern Ro…" instead of "Importing di…antern Road".
- **Rename Chapters** shows "Pad numbers to … digits" in full.
- **A book that changed after it was made says so the same way** on its card, its row and
  its panel: what changed (details or audio) and since when.
- **Settings → General starts with the library folder**, which was under CDs, and its other
  rows are in headed groups: Added files, Tags and file names, Pictures.
- **The card under the pointer grows a little**, to show which book the pointer is on (not
  when Reduce Motion is on; its deeper shadow says it then).
- **Find Chapters carries its name in the toolbar** while there is room, like Create
  Audiobook.
- **The Queue no longer has the book panel beside it**, and Create Audiobook is dimmed
  there: the Queue shows no selected book. The panel is back with the library.
- The Description box is filled like the fields above it; sheets end in what they do
  (Rename, Save, Use) rather than OK; the Import CD window's "Insert an Audio CD" is
  capitalised like the other empty states; the library folder's footnote is two lines.

### Made books stay, as audiobooks

- **A made book no longer leaves the library when its working audio is cleared.** It stays
  as the audiobook it was made into, read where that file is, so it can still be played,
  have its details updated and be sent to a server. The audio it was made from (ripped CD
  tracks, the library's copies of added files) goes to the Trash when the app quits; Undo
  brings it back until then. A book whose audiobook isn't where it was made is left as it is.
- **Audiobooks in the sidebar** lists every book that has been made.
- **Audiobook → Add Made Audiobooks…** lists audiobooks made earlier: choose the files, or
  the folder they are in (its M4B files are taken). Each becomes a book with the title,
  author, reader, cover and chapters its file carries, and counts as made. Nothing is
  copied; a file the library already has isn't listed twice.
- **The question after making is three lines**, not a list of every folder: what stays,
  what goes, and where the added files are ("74 files in 37 folders, in …"). Trashing the
  added files is the marked choice; the settings in Settings → General are named to match
  (Clear the Working Audio).
- A book that is its own audiobook isn't offered Create Audiobook, which would write over
  the file it reads.
- **Remove from Library asks about the files**, with two ticks. *Move their audio in the
  library to the Trash* is on: untick it to take a book out of the app and leave its audio
  on disk in the library folder. *Also move the audiobook to the Trash* is off: an
  audiobook you made stays where it is unless you tick it. Each tick shows only when the
  selection has such files, and counts the books it is about. Files go to the Trash when
  the app quits, so Undo brings everything back until then.
- **Settings → General: Send new audiobooks to a server.** A switch for each server that is
  set up (the same switch as in Services; servers still missing their settings aren't
  offered), and **Once it is sent**: keep the book on this Mac, or remove the book and its
  files. With the second, a book leaves the library once its new audiobook has reached every
  server it is sent to; its audiobook and working audio go to the Trash when the app quits,
  and Undo brings it back until then. A book that didn't arrive stays.

### Less memory for a library of covers
- **The library's cards and rows draw covers from small copies** made in memory (480 pixels on
  the longest side), not from each cover whole: a 1500-pixel cover took about 9 MB once drawn,
  its small copy about 1 MB. The cover files themselves are untouched, and the book panel
  still shows the selected book's cover whole.

### Less memory when the window opens
- **Opening the library no longer takes some 220 MB for a moment** when no book's details
  show: the sunken edge of the Group By and Show As bars was drawn in a way the system
  renders at great cost. It is drawn another way now and looks the same.
- **The book panel's Language menu takes about 10 MB less**: its 180 languages are listed
  when the menu opens instead of being kept ready all the time.
- **Covers' small copies fit the display.** They were made for a Retina display (480 pixels)
  whatever the display; on a plain one they are 240 pixels now, a quarter of the memory with
  nothing lost to the eye (about 24 MB less for 37 books). Connect a sharper display and the
  copies are made again for it.

### Select every book at once
- **⌘A selects every book shown** in the library, in the grid as in the list, wherever you last
  clicked: all the books of the sidebar's list, narrowed by the search. The panel then offers
  Create and Find Chapters for all of them. In a text field ⌘A still selects its text.
- **Deselecting:** a click on the empty space between or under the cards deselects every book,
  and so does Edit → **Deselect All** (⌘D).

### How complete a book's details are
- **A book says which details it still lacks.** The checklist has a new line for the reader,
  genres, year and description: "No reader or year" with half a grey circle, and a green tick
  once all four are there. It is never orange: orange stays for what a book needs to be made
  (title, author, cover, chapters). Fetch Metadata… is on that line when it is the one to fix.
- On a **card**, the first round button has half a circle in place of its tick until the
  details are complete. In the **list**, a book with nothing else missing names them in grey.
- The **sidebar** has two lists: **Missing Basics** (no title, author or cover; this was
  Missing Details) and **Missing Details** (a detail still to fill in).

### Check Library
- **Check Library shows how far it is.** Its progress bar fills as the books' folders are read,
  in place of a spinner: on a big library on a network disk the wait has an end in sight.

### Earlier CD rips
- **An earlier rip's CD set is found by itself.** A book added from ripped CD folders is looked
  up among the catalogues' CD sets while it is prepared, as an inserted CD is. Its review then
  shows the set's cover and reader, and says how many discs the set has ("11 discs in the
  set"); Use and Next sets that, so the book shows which discs are still missing. When two sets
  fit, none is chosen.

### Easier to read, and to hear with VoiceOver
- **Small text is darker in light appearance.** Grey second lines, links, and orange, green and
  red words are each at least 4.5:1 against the window (they were 2.2:1 to 4.0:1). The faintest
  grey is no longer used for words; "Unknown Author" is in italics.
- **VoiceOver:** Review's Title and Author fields say which they are; each checklist line says
  its state ("No cover, Needs attention"); the cover well is one image, said once; a card
  without a series has no empty stop; the window is announced with the library folder's name,
  not its whole path.
- **VoiceOver, the other windows:** the tick boxes in Find Chapters from Pauses say their
  chapter; Rename Chapters' pattern and start number, Fetch Metadata's search field and More
  Info's date are named; Choose Cover has one "Choose a Picture…", not two.

### Look and feel: Apple's guidelines review
- **Small links are easier to hit.** The checklist's links ("Find", "Create", "Fetch
  Metadata…"), Review's "Other Matches…", "Other Covers…" and its "…" menu, a card's chapters
  line and a genre's remove button are each at least 20 pt to click, the Mac's minimum.
- **A book's next step is at the top of its panel**, not at the window's bottom edge, where a
  window moved partly off the screen would hide it. The extra "Choose Cover…" under the cover
  is gone; the checklist has it.
- **No Liquid Glass among the books.** The round buttons on a card and the Authors / Series /
  Readers bar are plain controls; glass stays in the toolbar.
- **The toolbar can be customized** (View → Customize Toolbar…), and View has Show/Hide Sidebar
  and Show/Hide Toolbar.
- **Review selects the book it shows** in the library behind it, so the sheet and the window
  never show two different books.
- **Waiting isn't missing.** What waits for a review has its own mark (a waveform) in the accent
  colour, in the checklist and on a card; orange is kept for what is missing.
- **Fetch Metadata's list has the room** until a book is chosen, so long titles show whole.
- **The empty Queue is quiet:** Run isn't lit green while nothing runs or waits.
- **Second lines are 11 pt**, not 10: a card's series and chapters, the list's rows, the queue's
  details, a search result's author and year, and the sheets' explanations.

### Look and feel: the rest of the design review
- **One tinted button in the window.** Create Audiobook is tinted in the toolbar only when the
  book panel isn't already showing it as the one book's next step.
- **Card buttons show "done" with a tick**, and "waiting for you" with a dot, not by colour
  alone.
- **A click on a card only selects it.** The chapters line under the title ("4 chapters ·
  2:48:00 ⌄") shows and hides the chapters, as Space does; chapters already showing follow the
  selection. The grid no longer shifts on every click.
- **Fetch Metadata lies on a cover only when the book has no title or author.** A named book
  has it in its first round button, its checklist and the menu.
- **The window narrows to 1160 pt** with the panel open (860 without), from 1380: in a narrow
  window the status display is shorter and Create Audiobook is a symbol.
- **Mark as Complete moved from the toolbar to the Audiobook menu**, where it was missing; it
  stays on the checklist line and as the next-step button. Toolbar tooltips are one sentence.
- **Queue:** Run / Pause is the control; **Clear…** is a button of its own beside it.
- **Fetch Metadata:** result titles have the row's width, on two lines, with the catalogue's
  name under them (they were cut to a few letters). The catalogues searched are one menu
  beside the search field ("All Catalogues", "2 of 5 Catalogues").
- **Audiobook Options** says less: the levelling line shows only when levelling is on, and how
  parts are cut and why a part has a longest length is behind the help button beside Long
  Books.
- Wording: "Find Book Info" and "listening for chapters" are gone; it is Fetch Metadata and
  finding chapters everywhere.
- **An empty library has one empty state.** The book panel stays away until there is a book,
  and of Choose Files… and Import CD… the one that fits is tinted: Import CD when a disc is in
  the drive.
- **The play controls show once a book with audio is selected** or something is playing.
- An open book's chapter list has no stripes running on under its last chapter.
- A book without a title shows its placeholder as large as a title's first letter would be.

### Found by trying a batch of real books
- A folder with a **playlist** in it no longer adds every track twice (once from the folder,
  once from the playlist).
- **A book's language is told more reliably.** Three stretches of the first file are tried in
  place of one, a stretch the recogniser fails on is tried again a little later, and the
  commas a recogniser writes for speech it can't follow no longer count as words. A Finnish
  book that was asked about is now told by itself.
  A file moved into its book's folder while it was being listened to is listened to again
  there; before, the move made the listening fail and the question come up.
- **Chapters aren't named with their first sentences.** "Name chapters with the titles the
  reader says" is offered only when most chapters have a short title (six words or fewer); a
  reader who pauses after each chapter's opening sentence doesn't make those sentences titles.
- The language question says "It doesn't sound like English **or** Finnish".
- **A book whose opening was misheard still gets its match.** When the catalogues have nothing
  for the title and author heard, they are searched with the book's own title and author, as
  its files' tags wrote them. A Finnish book whose reader says the title before the author
  ("Lindqvist" by "Talviyö Henrik", as heard) is now found as "Majakanvartijan talvi" by Henrik
  Lindqvist.

### Review is one click from everywhere a book shows
- A book with something found says **Ready to review** and its next step is **Review…**: the
  button under its panel, its checklist's chapter line ("Ready to review: details and
  chapters"), its card's chapter button, and its row in the list all open Review at that book.
  Review comes before Fetch Metadata and Choose Cover, since it fills those in.
- The **"Detected from book" box is gone** from the panel, with its Fill In, Use as Detected,
  Check Spelling…, Use, Not This Book, Use Chapters and Not Now buttons: what they did is in
  Review. A book from an earlier library with details detected and never used gets one line
  under its checklist with **Review…**.
- A book still being prepared has no next-step button; its checklist says what it was
  recognised as and how far it is.
- The toolbar's waveform button reads **"3 to Review"** when books wait and opens Review;
  otherwise it is Find Chapters as before. The sidebar's To Do starts with **To Review** and
  its count. The queue's section is "Ready to Review", and Audiobook → **Review…** takes the
  place of Chapters Found… (⇧⌘L stays Find Chapters).
- A book you have reviewed isn't offered for review again by what it was offered before, and
  **Don't Use** also puts the catalogue's chapter list away. A book deleted while it waited is
  no longer counted. Choosing a book in Other Matches… replaces the match Review showed.
- **Search Again says when the catalogues couldn't be reached**, in orange on the match line,
  and keeps the match from before; Return stays on Search Again to try once more.
- Review's chapters line tells a book whose chapters you put away ("the chapters found were
  put away") from one where no heading was heard.
- Stopping the last book still being prepared no longer swallows the note that the others are
  ready to review.

### One Review sheet for details, cover and chapters
- **Review** takes the place of Chapters Found. It shows one prepared book at a time: its
  title and author to type over, the book the catalogues gave for it with its series and year,
  its cover, what else would be filled in, and its chapters beside the catalogue's recording
  ("2 h 48 min · 4 chapters · same length", or the difference in orange). **Use and Next**
  (Return) gives the book what is shown and moves to the next; one Undo takes a book's review
  back. **Skip** leaves a book waiting.
- **Search Again** looks the catalogues up with the title and author you typed, and the match,
  cover and chapter line change in place. When the catalogue spells the title or author
  differently, **Use This Spelling** puts its spelling in the fields. What is in the fields is
  what the book gets; an empty field takes the match's.
- **One menu says what happens to the chapters**: the chapters found by analysing with the
  catalogue's names, the chapters found, the catalogue's names on the book's own chapters, the
  catalogue's times and names, or keeping them as they are. The best that applies is chosen.
  Headings that look wrong (a number passed over, a count starting at two) show their warning
  with the heading list open, and the menu starts at keeping the chapters, so Return never
  cuts a book at them.
- **Other Matches…** and **Other Covers…** open Fetch Metadata and Choose Cover for the book
  and come back to its review, with what you typed still there. **Not This Book** puts the
  match away. Analyse Again, Find Chapters from Pauses… and Don't Use These Chapters are in
  the "…" menu beside Check and Change….
- The catalogue's chapter list is looked up for the match shown, before the book carries its
  title and author.

### Added books prepare themselves
- A book **added from files is prepared without being asked**: the first minute of each added
  book is analysed first, to recognise its title, author and reader and look it up in the
  catalogues, so ten books dropped together are all recognised within minutes; then each book
  is analysed in full for its chapters. Nothing is filled in by this: what was found waits for
  your review. While it runs, the book's card and panel say what it was recognised as and how
  far it is ("Probably “Quiet Engines” by Tomas Reyes · preparing 40 %").
- A book whose start says nothing, but whose files' tags give a title, is **looked up by its
  tagged title and author**. A tagged title with no author takes a match only when one book
  alone carries that title.
- **The language is asked once per add.** A book's language is still told from its sound; for
  the books of an add (or of a Find Chapters on several books) whose sound fits none of the
  Mac's speech models, one question covers them all. A book read in another language is put
  right in its Language menu.
- A prepared book with nothing found and nothing missing doesn't ask for a review. A ripped CD
  set joins the same list once its last disc is in.
- **Settings → Book Info → Prepare added books automatically** (on) turns it off: then nothing
  runs until Find Chapters is asked, as before. The existing switches for detecting details and
  for the catalogue lookup still limit what preparation does.
- The book the catalogues gave is now kept with the book itself rather than with what was heard
  at its start; libraries saved before are read as they are.

### Audible as a catalogue
- **Audible** is a new catalogue for Fetch Metadata and Choose Cover: title, author, reader,
  the series with the book's number, year, genres, description, a cover up to 2400 pixels, and
  the chapter names and times of Audible's recording. No Audible account is needed.
- It is **off until you switch it on** in Settings → General → Plugins. It is unofficial: the
  catalogue is read from the address Audible's own apps use, which Audible doesn't document or
  offer to other programs, so it may change or stop working. It is asked only when you search
  and for the book you pick.
- Settings → Book Info has **Audible store** (United States, United Kingdom, Canada, Australia,
  India, Germany, France, Italy, Spain, Brazil, Japan): each store has its own catalogue.
  Audible has no Finnish store and almost no Finnish books; it helps with English ones.
- Fetch Metadata's note on where chapter names and times come from names the catalogues that
  are on and have them, not AudioSilo alone.

### The book panel shows the next step
- The button that stays at the bottom of the book panel is now the book's **next step**, and
  the only tinted button there: **Fetch Metadata…** while the title or author is missing, then
  **Choose Cover…**, **Find Chapters** or **Check Chapters Found…**, then **Create Audiobook**
  (or **Update Audiobook Details**, **Mark as Complete…**, **Update Original Files…** where
  those fit). When details were detected from the book, it offers those first. It goes away
  when nothing is left to do, or while the book is analysed or waits in the queue.
- Each **Checklist** line has its own link at its end again: Fetch Metadata…, Choose Cover…,
  Find / Check… / Edit for the chapters, and Create, Create Again or Update on the last line.
  The full-width Fetch Metadata button under the checklist is gone; the first line has it.
- **Create Audiobook** in the toolbar is tinted only when making the audiobook is the next
  step for every selected book. It works as before for a book that still lacks something.
- **Apply Details to Original Files…** is no longer the pinned button. It is **Update Original
  Files…**, as in the menus, a small button in the panel's Audiobook section, shown when the
  files the book was added from can take the details.
- The buttons in the "Detected from book" box are ordinary ones; the next step carries the tint.

### Fetch Metadata can fill in only what a book is missing
- Fetch Metadata has a second button, Fill Missing Only, beside Use Chosen Details. It takes
  from the chosen books only the details the book has nothing for yet (title, author,
  reader, series, genres, year, language, description, cover) and leaves the rest, and the
  book's chapters, as they are. Use Chosen Details replaces them, as before.
- A book that has its series and lacks its number or the series' size gets just those, when
  the catalogue's series has the same name. The button is grey when the chosen books have
  nothing the book lacks, and pointing at it says which details it would fill.

### A book's series and its number from the Finnish bookshop and libraries
- A book found in Suomalainen Kirjakauppa gets its number in the series ("Adam Kessler,
  Book 3"), not the series' name alone. The shop gave the number all along and it wasn't
  read. Where the shop numbers a book's e-book or paperback and not its audiobook, the
  audiobook takes the same number.
- A book that already has its series and no number gets the number (and the series' size,
  where a catalogue knows it) when its details are looked up again; a number typed by hand
  is kept. The shop doesn't say how many books a series has, so "of 6" still comes only
  from AudioSilo, from the files' own tags, or typed.
- Finna gives the series too ("Iida Harju, Book 12"): the libraries' records hold it and
  it was never asked for. A record that leaves the series out (a CD set's often does) takes
  it from another edition of the same book, and a publisher's list such as "WSOY äänikirja",
  which has no number, isn't taken for a series. Series is now one of the details Finna can
  be chosen as the source of.
- A publisher's list or the author's name isn't shown as a book's series any more. The shop
  and the libraries file a book under its publisher's list in the same place as a series
  (Viimeinen kirje under "Otavan äänikirja", Odette under "Minerva Crime"). Left out are a
  series named as the author is, one named for the kind of product ("äänikirja", "pokkari"),
  and one without a number that has the publisher's name in it. Books that already have such
  a series keep it until it is cleared by hand.
- Apple Books and Open Library say nothing about series in their search answers, so they
  still give none.

### Chapters found can be used from the library, and are still there after a restart
- A book whose chapters were found and not used yet says so again when the app is opened:
  the chapters button on its card is orange, and the book is back under Chapters Found,
  Waiting for You in the queue. Before, only the details panel hinted at it.
- Clicking such a card lists the chapters found under it, each with where it starts, with
  Use Chapters right there. Check and Change… opens Chapters Found at that book, and Don't
  Use puts the found chapters away until Find Chapters is asked for the book again.
- In Chapters Found every book has its own Use Chapters and Don't Use. Books are no longer
  ticked to begin with: a book gets chapters only when its own button is clicked, or when it
  is ticked and Use Chapters in N Books is.
- Check and Change All on a card lists every heading with a tick to leave it out, its name
  to type over, and what the reader said there. This takes the place of the separate Review
  window, which is gone; From Pauses… is on the card of a book where no headings were heard.
- The queue's Pause and Clear buttons are one bar, like Authors / Series / Readers, in the
  middle under the status display: Run, Pause and Clear. Run is green while the queue runs,
  Pause orange while it is held; the others are grey and take their colour (Clear is red)
  under the pointer. Clear asks before it takes out what waits.

### Chapters Found looks like the library, and shows what it found
- Chapters Found (See Results in the queue) shows a card per book, as the library does: the
  cover, the title and author, and one line that says where the book stands: green with how
  many chapters were found, orange when something is worth a look, grey when no headings were
  heard. A ticked card has the accent border, and Tick All / Untick All is at the top.
- Each card lists the chapters the book would get with where each starts: the first four, and
  Show All for every one in two columns, so a book can be checked without opening Review.
- A card points out what looks wrong before the chapters are used: a count that starts at 2
  (chapter 1 wasn't heard) and numbers passed over ("Number 83 wasn't heard").
- The explanation is one line in place of a paragraph, and the button says what it does: Use
  Chapters, or Use Chapters in 3 Books.

### Chapter finding: past a hundred, counts that begin again, and first chapters
- Chapter numbers from a hundred on are read. Finnish dictation writes them in pieces: "Luku
  10 8" for 108, "Luku 1 15" for 115, "Luku 8 0 kolme" for 83, and once "Lu 100". A book of
  115 chapters that stopped at 99 (and lacked 83) now gives all 115.
- A book of titled sections that each count their chapters from one, with no "Osa" said, no
  longer shows "Luku 1" to "Luku 5" over and over: each count is named as a part by its place
  ("Osa 3, Luku 1"), once the count has begun again at least twice. A section of a single
  chapter is kept. One such book gives 152 headings in 31 parts (151 before, none told apart).
  Where a section's "yksi" isn't heard, the part begins at its "Luku 2".
- The first heading in a file's first five seconds starts its chapter where the file starts,
  so a section's title or a date said before it is no longer left at the end of the chapter
  before.
- In a book that says "Luku" before its numbers, a number said alone (a time, a list in the
  text) is no longer taken for a chapter, unless it fills the one gap in the count. Two books
  lose 4 stray chapters each (41 to 37, 30 to 26 headings).
- First chapters that were missed: "yksi" said after the reader's name with a second's pause
  before it and a long one after is chapter one; the first five minutes of a book's first
  file are heard whole, since the first heading may follow a list of characters with hardly a
  pause; and "Ensimmäinen osa. Ensimmäinen luku." said in one breath gives both. Two books
  that began with "Opening" and chapter 2 now begin with chapter 1.
- A number run together with the word after it in a book that counts with numbers alone ("4 0
  päiväkirja" read as "40. päivä") stays "Luku 40".
- Books analysed before this version are analysed again the next time Find Chapters is asked
  for them: what is kept from an analysis is the headings it took, not the words.
- Not changed: books whose chapters are headed by a name, a date or a title alone (six of the
  books tried) still give few or no headings; that kind of heading stays parked.
- `--try-listen heard <book folders…>` prints what was kept from a book's analysis as Chapters
  Found puts it together, without listening.

### Cards side by side, authors by surname, chapters under a card
- The cards now fill each row, as many as fit, in place of a row per author: the card says
  who the book is by, with its series (or its reader) under that.
- Authors and readers are in order of surname, in the grid and the list: "Grant Ashby" comes
  before "Aarni Vuorela". Of several people the first counts, and a lower-case "van" or "de"
  stays with the surname.
- A click on a card unfolds the book's chapters under its row: where the chapters stand, Find
  and Edit Chapters, and every chapter (under its disc for a CD set) in up to three columns,
  each with a button that listens from there. Another click, Space or the ✕ folds them away.
- A book that has not been looked up yet has a Fetch Metadata button on its cover.

### The library shows its books as cards
- The library is now a grid of cards: the book's cover across the top, then its title, who it
  is by, its chapters and length. The list is still there for those who would rather have rows:
  the two buttons at the right of the bar over the library switch between them (also View → as
  Grid ⌥⌘1, as List ⌥⌘2), and the choice is kept.
- Under each card's details are four round buttons for what a finished audiobook needs: title
  and author, cover, chapters, and the audiobook itself. A button is green when that part is
  done and grey when not, and a click goes to where it is put right: Fetch Metadata, Choose
  Cover, Find, Review or Edit Chapters, and Create Audiobook.
- In the grid a click selects a book (⌘ and ⇧ add to the selection), a double-click or Return
  opens it, the arrow keys move between cards, and a right-click gives the same menu as the list.

### Bars of choices are one glass control
- The bars that switch one thing between a few views or modes (Authors / Series / Readers
  over the library, Audiobook / Music in Import CD and in Settings → CDs) are now one row with
  rounded ends, sunk into the window, in which the chosen segment is a raised piece of Liquid
  Glass that slides to the next choice. The chosen one used to be a blue button among grey ones.
- A segment lightens when the pointer is over it and darkens while pressed.
- Tab reaches the bar when keyboard navigation is on, and the arrow keys choose; VoiceOver
  reads the bar by its name and says which segment is selected; a disabled bar is dimmed.

### A book added again no longer fills its folder with copies
- Removing a book and adding the same files again before quitting put a second copy of every
  file and the cover beside the first ("Name 2.mp3", "cover 2.jpg"), a third the next time, and
  left the earlier ones behind: the removed book's folder is only trashed when the app quits,
  and the new book took that folder. A file the folder already holds with the same content is
  now used as it is, and when the app quits, what only the removed book listed goes to the Trash.
- Undo after adding such a book again brings the first book back; it used to leave the folder
  without its `book.json`, so neither book was listed.

### Chapters found in books that count them differently
- A number said alone is now a chapter when the next one runs on from it, so a book whose
  count begins again in every part or file, begins at 2 after a part heading, or whose first
  chapters were missed is no longer left with a few headings or none. One number that fits
  nowhere is still left out.
- In the first five seconds of a file a heading needs a shorter pause before it: readers go
  straight from a jingle or a date to "Osa yksi" or the chapter's number.
- "Päivä yksi" is a heading, for a book told day by day.
- Five Finnish books that gave 0, 0, 0, 9 and 22 headings give 1 (all it has), 31, 32, 151
  and 51.

### Finding chapters by listening is several times faster
- A chapter heading is said after a pause, and a file's pauses are measured in under a second.
  So only the start of each file and 20 seconds after each pause of 2 seconds or more is
  heard, two such stretches at a time. Three Finnish books of 12, 12 and 3½ hours took 4 min,
  1½ min and 26 s (13, 20 and 4½ min heard whole), with the same headings at the same times.
  How much is saved depends on how often the reader pauses; a file whose reader pauses all
  the time is still heard whole.
- Settings → Book Info → "When finding chapters, listen only after long pauses" turns it off,
  to hear every file whole should a book's headings be missed.
- Tried and not kept: playing the audio faster (no gain at 1.5×, most words lost at 2×), and
  hearing more than two things at once (no gain: the recogniser works on one shared chip).

### Finnish part and chapter headings the finder passed over
- "Toinen luku" followed at once by a title that begins with a number word ("ensimmäinen…"),
  or "Toinen osa" by a title that begins with "X" (read as the Roman numeral ten), was not
  found. A heading word that reads two ways is now taken the way its pauses set it apart.
- A part heading the recogniser writes as one word is found: "Neljäs osa" heard as
  "neljäsosa", and "10. osa" run together with its title. As these are also everyday words,
  they count only when they are the next part in order.
- The chapter number said after a part's title ("Viides osa. Velka. 25.") is found with the
  short pause readers leave there, so the chapter is named "5. osa, Luku 25".

### Finnish books are heard all the way through
- The Mac's dictation recogniser (Finnish, Swedish, Danish, Norwegian, Dutch, Polish and
  others) now and then fails inside a file without saying so, and gives nothing for the next
  minute of speech. In four Finnish books every file had such stretches; one 25-minute file
  lost nine of them, a third of its words. A stretch of 15 seconds or more with no words is
  now heard again on its own, in shorter pieces when it fails again, so headings said in it
  are found. Listening takes a little longer for it.
  A book analysed before keeps its old result: use Analyse Again in Chapters Found.
- A heading with a number said just before it ("Yksi. Luku yksi": a part's number, or the
  chapter's said twice) was passed over, as the pause came before the number and not before
  "Luku". It is found now, and the chapter starts at the number.

### Finnish chapter headings from twenty on are found
- Find Chapters stopped finding headings in Finnish books after "Luku 19". The Mac's Finnish
  recogniser writes a number from twenty on digit by digit ("Luku 2 0", "Luku 2 1"), which
  wasn't read as a number. Digits said together with no pause between them are now one number.
  A book analysed before keeps its old result: use Analyse Again in Chapters Found.

### Adding from a network share starts sooner and shows it is looking
- Adding a folder from a network share sat at "Looking for audio files…" for minutes before
  the first file came in: every folder was read three times over, with a question to the server
  for each file. Each folder is now read once. On a share whose server takes its time to
  describe a folder, the first look through a big folder still takes a while (about half a
  minute for 1,700 files on the share this was measured on, where it was two minutes).
- While it looks, the status display counts the audio files found so far, and Cancel stops it.

### Audiobookshelf, Plex and Jellyfin each have their own settings, and books can be sent
- Settings → Services lists each server on its own, with only what that server needs:
  Audiobookshelf its address, API token and library (or a folder); Plex and Jellyfin their
  library folder, and for a scan afterwards their address and key (Plex token, Jellyfin API key).
  The settings show at once; the switch that sends each new audiobook there turns on once they
  are filled in. Check Connection says whether the address and key work and lists
  Audiobookshelf's book libraries.
- Audiobookshelf can now get books uploaded over the network, so no shared folder from the
  server needs to be open on the Mac.
- Books made before can be sent: right-click them in the library → Send to Audiobookshelf (or
  Plex, Jellyfin), or Audiobook → Send to Server, which also sends audiobook files chosen in the
  Finder. The status display shows each book's bar while it goes.
- What was set in the single Copy to Home Server moves to the server it was set to. A service
  switched on but never set up is left off, so new audiobooks don't each end in an error.

### Several books made in a row: each with its own bar and time left
- With several books queued, the status display and the queue showed one bar and one time
  left for all of them, so four minutes for a book of thirteen read as "50 min left". They now
  show the book being made ("Creating “Heretic”"), its bar and its time left, and the step
  says where it is in the queue ("Book 3 of 13 · part 1 of 2").

### Books whose reader says no chapter headings
- Find Chapters keeps what it heard in each file, so a book analysed before shows its result at
  once. The status line now says so ("… was analysed before: 0 chapter headings heard") instead
  of looking as if nothing was tried.
- In Chapters Found, a book with no headings heard has Analyse Again, which listens to every
  file again, even those done before, and, when a catalogue's chapter list is waiting for the
  book, Use AudioSilo's, which cuts the book at that list's times (Undo takes it back).

### Add a chapter your list is missing
- When Find Chapters misses a chapter, Compare Chapter Names (in Fetch Metadata, comparing by
  time) shows it as "Not in yours" with an Add button. Add puts just that chapter in, with the
  catalogue's name, where it starts; the rest of your chapters stay as they are. The start is
  moved by as much as the chapters around it are apart, as recordings drift a few seconds.
  Undo takes it back.
- Missing chapters can be added in any order: each Add works out where its own row's chapter
  goes from your chapters as they are at that moment, so adding 5 before 4 puts both in their
  places, and a chapter already added isn't added twice.

### The status display: nothing clipped, and a sign it is still going
- The title in the toolbar's status display ("Analysing “…” for chapters") was clipped at
  the top by a hair. The toolbar draws that field at a fixed height, so the progress bar under
  the step is now a slim line instead, and the three lines fit.
- While something runs, its icon moves: the waveform ripples while a book is made or heard
  for chapters, the disc turns while ripping, and adding files pulses. On a long book the bar
  can creep; the icon shows it hasn't stopped.

### Files longer than 13½ hours no longer stop the queue
- Find Chapters stopped for good part way through a 30-hour book in one MP3 (A Column of
  Fire), and the books queued after it never started. The Mac's decoder stops without an error
  once one read has given about 2³¹ samples, 13½ hours at 44.1 kHz. Long files are now read in
  pieces of at most 4 hours, for Find Chapters and when an audiobook is made, which stopped at
  the same place.
- A read the decoder keeps waiting for more than 90 seconds is stopped and the file reported,
  so the queue goes on with the next one; taking a book out of the queue now stops its file
  even while the decoder is waiting.

### A new name: SonusLibri
- Audiobook Maker is now **SonusLibri**, Latin for "the sound of the book" (*sonus*, sound +
  *libri*, of the book or books). The app, its window, menus, messages and documents use the
  new name.
- The hidden names move too, the first time SonusLibri opens, so nothing is lost: settings
  (to `local.sonuslibri.app`), a library's working folder (`.audiobookmaker` becomes
  `.sonuslibri`), the default library folder (`~/Music/Audiobook Maker` becomes
  `~/Music/SonusLibri`), and a saved Audiobookshelf token (to the keychain entry
  "SonusLibri: Audiobookshelf"). Disc lookups name the app `SonusLibriForMac`.
- macOS asks once more for speech recognition, notifications and control of the Music app:
  it keeps those permissions per app ID, and they can't be moved.

### A refreshed look for macOS 26
- Library rows show larger covers; a book without one shows its title's first letter. What a
  book still lacks is one quiet line ("No title and 2 more") instead of an orange list, and
  the row leaves out the author, series or reader the list is grouped by.
- The details panel names the book under a larger cover (title, author, length, chapters,
  discs); its section buttons are plain text; one or several selected books show the
  standard empty view.
- The player bar sits on the system bar (the list blurs under it), shows the book's cover,
  and has a scrubber with the time played and left.
- The toolbar's status display is drawn by the toolbar's glass; Import CD is no longer red,
  so Create Audiobook is the one tinted button. Eject is in the Audiobook menu too.
- The detected-details box is a plain group box; the app's own shapes use two corner sizes.
- Esc closes Check Library, like every other sheet.
- The library window no longer crashes when it is made narrower than about 1000 points with
  the book details open (by dragging, opening the details, or starting from a narrow saved
  window); it stops at the width its columns need.
- The book details panel has its own part of the toolbar: Book Details and the search field
  sit over the panel, and the list's buttons end at the panel's edge instead of running under
  it. With the panel open the window stays wide enough (1380 points) for every button up to
  Create Audiobook; opening the panel in a narrower window widens it.

### Update Original Files
- **Audiobook → Update Original Files…** (also in a book's right-click menu) writes a book's
  details and cover into the files it was added from, without making a new audiobook. The
  audio is copied as it is, so it takes seconds; each file keeps its name and place, and the
  old one goes to the Trash.
- It asks whether to write the book's chapters too (**Update Details and Chapters**) or keep
  each file's own chapter marks (**Update Details Only**). A chapter that runs on into the
  next file is named again where that file starts.
- Only AAC audio in .m4b, .m4a or .mp4 files can be updated this way, and only while the files
  are still where they were added from; otherwise it says why. CD rips have no original file.

### Mark as Complete, and a checklist that is only a checklist
- A book added from M4B files can skip Create Audiobook: **Mark as Complete** (the seal beside
  Create Audiobook) writes its details, and its chapters if you like, into those M4B files,
  their audio copied as it is, and the book counts as done. Create Audiobook is still there to
  encode it again.
- The checklist's last line says where the book stands as an M4B: **Not an M4B yet** (grey),
  **Already an M4B** or **Complete** (green), **M4B made** with the date (green), or changed
  since (orange).
- The checklist lines have no buttons any more: Fetch Metadata is under it, Create Audiobook
  in the toolbar, and chapters are edited in the middle.
- For a book that already is an M4B, the panel's apply button always writes into its own
  files.

### Settings: Services, Features and Notifications
- A new **Services** tab holds the servers made audiobooks can be sent to (Copy to Home
  Server), each with a switch to turn it on and its settings once it is on. Services added by
  plugins appear there too. **Output** keeps where files go and Send to Books / Send to Music.
- In **General**, the plugin list is now **Features**, without the Books, Music and home server
  switches (they are in Output and Services). Every switch in Settings is green when on.
- **Sounds** became **Notifications**: a notification when an audiobook is made can be turned
  on or off (new), as can the one when a CD is done (moved from the CDs tab), beside the sounds.
- **General → Once an audiobook is made** decides what becomes of what it was made from:
  **Ask Each Time** (the default), **Keep Them**, **Remove the Book from the Library** (its
  ripped CD tracks or copied files go to the Trash when the app quits; Undo brings it back
  until then), or **Remove It and Trash the Added Files Too** (also moves the files you added,
  such as MP3s, to the Trash). The note under it says what the choice does. When asked, the
  answer can be kept with **Do this every time**.

### See AudioSilo's chapters against yours
- In **Fetch Metadata**, the chapter section shows the book as a bar of its chapters, and a
  chosen recording (AudioSilo's) as a second bar on the same scale in a quieter colour, so a
  different length or breaks in other places show at a glance. Chapters that start or end more
  than 15 seconds from the other list's are orange, and a line marks where the shorter one
  ends. Hovering a segment gives its name, start and length.
- **Compare Chapter Names…**, beside the bars, lists both side by side: names, start times, how
  far apart the starts are, and how many line up. Names that differ only in case, accents or
  punctuation count as the same; other differing names show in orange.
- Under the bars, **Use times from AudioSilo** and **Use names from AudioSilo** say what the list
  does: both cut the book at its times with its names; names alone go on your chapters in
  order, keeping your times; times alone keep your names when the counts agree and number
  the chapters otherwise; neither leaves your chapters as they are.

### The book panel: checklist first, and an apply button that stays
- The **Checklist** now comes straight under the cover, before the details.
- **Fetch Metadata…** (what was Find Book Info) is a full-width button under the checklist,
  instead of a small link in the Details header; the menu and a book's right-click menu use
  the same name.
- **More Info…** (copyright, comments and the other tags) moved from the panel to a book's
  right-click menu; it is still in the Audiobook menu.
- A button at the bottom of the panel stays in view however far it is scrolled:
  **Update Audiobook Details** when only a made audiobook's details changed, otherwise
  **Apply Details to Original Files…** (Update Original Files, which asks first).

### CTDB repairs read errors
- New: when a ripped disc differs from the other rips in the CUETools database, the wrong
  samples are put right from the database's repair data, then the tracks' files are made
  again and the disc is checked again. It mends damage of up to about half a second in each
  place, and only when the mended disc matches the other rips exactly. On by default in
  Settings → CDs → CUETools Database; never done to earlier rips brought in from files.

### Tests on GitHub Actions
- The portable part (Core and the portable plugins) is built and tested in Linux on every
  push and pull request.

### Copy to Audiobookshelf, Plex or Jellyfin
- New: Copy to Home Server (Settings → General → Plugins, then Settings → Output). After an
  audiobook is made it is copied, with its cover as cover.jpg, into your server's library
  folder, laid out as the server reads it: Author/Series/Book N - Title for Audiobookshelf,
  Author/Title for Plex and Jellyfin.
- For Audiobookshelf the book's details go beside it as metadata.json (series, readers,
  description, genres, year, language, ISBN), and with the server's address and an API token,
  kept in the keychain, Audiobookshelf is asked to scan its book libraries afterwards.

### Check Library
- New: File → Check Library… reads every book's folder and the library's working folder and
  lists what needs looking at, changing nothing until a fix is chosen:
  - missing audio or pictures (Locate… copies them back from a folder you choose; Remove from
    Book takes them out, and Undo puts them back),
  - half-ripped discs (Throw Away…) and CD sets with discs still to import,
  - duplicates: two books of one title and author, or one CD imported twice,
  - books changed since their audiobook was made, or whose audiobook files were moved (Update
    Details or Create Again),
  - covers and chapter pictures larger than Settings → General allows (Shrink),
  - files in book folders and the working folder that no book uses, and folders left by
    stopped rips (Move to Trash…).

### Search the library, and Series and Readers lists
- New: a search field in the toolbar (Edit → Find in Library, ⌘F) narrows the library as you
  type, by title, author, reader, series and description, ignoring case and accents. It works
  together with the sidebar's lists (Not Created Yet and the others).
- New: the library can be listed by Authors, Series or Readers (the buttons above the list, or
  View → By Author / By Series / By Reader, ⌃⌘1–3). Each series has its books in order and says
  which are missing ("books 3, 4 missing"), up to the series' size when a book gives it.

### Even loudness across discs and books
- New: Level the Volume, in Audiobook Options for each book and in Settings → Output for new
  books. Each disc (or file) is brought to −18 LUFS when the book is created, its loudest moment
  kept under −1 dB, so the reader no longer gets louder or quieter from one disc to the next.
  Loudness is measured as EBU R128 / ITU-R BS.1770 says, once per file: CD tracks as they are
  ripped, added files when a levelled book is first created.
- The side panel shows each disc's loudness ("−21 LUFS").
- A levelled book is always encoded again, even when Keep Files as They Are could join its
  files; the options say so.

### Find Chapters from Pauses
- New: Audiobook → Find Chapters from Pauses… for a book whose reader doesn't say the chapter
  headings. Readers pause longer between chapters than between paragraphs, so chapters start at
  the longest pauses. The book is measured in seconds (nothing is played). The shortest pause
  starts at the length that sets the book's chapter pauses apart from the rest, and both sliders
  (shortest pause, shortest chapter) change the list at once. Each start can be heard or left
  out before they are used, and Undo takes them back. Find Chapters offers it when it hears no
  headings.

### Earlier CD rips come in as discs
- New: a folder ripped years ago with EAC, XLD or dBpoweramp, with its cue sheet or rip log,
  comes in as a disc of the book (CD 1, CD 2… from the sheet or the folder names) instead of
  loose files. The disc gets its identity from the table of contents, so inserting the same CD
  later finds it in the library, and a book nothing else names is looked up in the disc
  databases.
- New: lossless rips (FLAC, WAV, Apple Lossless) are checked against AccurateRip and the
  CUETools database from their files. The log's own verdict ("EAC log: all 18 tracks accurately
  ripped, no errors") shows beside the disc, and its read errors light the disc yellow.
- New: a disc ripped as one file with a cue sheet is cut at its tracks.

### Two drives rip at the same time
- New: with two CD drives, a disc in each rips at once, into the same book or two different
  ones. The status display shows a row and a bar for each disc, and its Stop button asks which
  disc to stop (or both). Disc numbers taken by a rip aren't given to the other disc. Their
  encoding takes turns so the two discs don't slow each other down; reading goes on in both.
- Changed: the library is saved while discs rip, so details edited meanwhile are kept. Files
  added and audiobooks queued wait until both rips end. Quitting asks once for both discs, and
  each continues where it stopped when it goes back in.

### Rips are checked against the CUETools database too
- New: after each disc, a second check compares the tracks as read with other people's rips in
  the CUETools database (db.cuetools.net), which knows many discs AccurateRip doesn't. It
  finds the drive's read offset by itself, so it works on a new drive and on another pressing
  of the disc. The status says “CTDB: the whole disc is accurate (2 other rips agree)”, or
  names the tracks that differ. Only the disc's table of contents is sent. It can be switched
  off in Settings → Plugins.

### Drives swapped while the app is open are noticed
- Fixed: plugging in another CD drive (or taking one out) while the app was open didn't change
  the drives Settings lists, so a new drive's read offset was only looked up at the next start
  or disc. Drives are now noticed as they come and go; one seen before keeps its offset, a new
  one has it looked up.
- Fixed: a remembered offset that matches nothing on a disc AccurateRip knows is worked out
  again from the disc, and the new one kept, instead of the check saying every track differs.

### A paused rip's report keeps the careful reader's findings
- Fixed: when a rip read with the careful reader was paused (the app quit) and continued later,
  the spots that never read the same twice in the tracks read before the pause were missing
  from the disc's report, so it could say “no problems” for a disc that had some. Each track's
  findings are now kept beside it until the disc is in its book.

### Enhanced CDs are recognised
- Fixed: on an enhanced CD (one with a data session after the audio: a PDF, pictures or a
  program), the disc IDs left the data track out, so MusicBrainz, CDDB and AccurateRip didn't
  know the disc. Each is now asked by the ID it keeps for such discs. The data track isn't
  ripped, and the track names a CDDB record gives it are left out.

### A CD set's ISBNs are kept with the book
- New: the ISBNs found for a book (its CD set's own first, then its other editions') are kept
  with it, so Choose Cover can look for covers by them later, also after the app is opened
  again. More Info has an ISBN field for typing in the number from the back of the box; it is
  tidied to thirteen digits, and a book found later adds its own after it. The ISBNs aren't
  written into the audiobook, and changing them doesn't mark a created audiobook changed.

### A book's folder follows its author and title
- New: changing a book's author or title (by hand, or with Find Book Info or a suggested
  book) moves its folder in the library to the new Author / Title, with its discs, cover and
  `book.json`, when the book is next written. A name already taken gets a number (“Title 2”),
  an author's folder left empty goes, and a change of case alone renames it too. Undo moves
  it back; a paused rip finds its finished tracks at the new place. Folders named by hand
  keep their names until the author or title is changed in the app, and a book whose audio
  the Mac is hearing at that moment keeps its folder. Created audiobooks in the output folder
  aren't touched (Update Details renames those).

### Update a created audiobook's details without creating it again
- New: when only a book's details changed since its audiobook was created (title, author,
  reader, series, description, genres, year, cover, chapter names and marks), its checklist
  says “Details changed since created” with **Update** (also Book → Update Details). The
  files get the new details with their audio copied as it is: seconds instead of hours. Each
  part is written beside the old one, which goes to the Trash once the new one is finished;
  files in the output folder chosen in Settings move to the folder and names the details give
  now, files anywhere else stay where they are. The copies in Books or Music aren't sent
  again, as they would be added a second time.
- When the audio changed (files added or taken out, other quality, cut into other parts), or
  the files were moved away, the checklist says “Changed since created” with Create Again.
  The book list marks both with “Changed since created”.

### The book heard at the start is looked up, and its chapter names offered
- New: after the start of a book is heard (on a CD set, as soon as disc 1 is ripped), the
  catalogues are asked for the title heard with the author's first name, then for the author,
  and the book found waits in “Detected from book”: “Probably *Anorak Kings* by
  Rhys Penrose”, with its cover. A misheard title is found when its letters or sound are close
  and the author agrees (“And Nora Kings” → Anorak Kings, “Defend Her” → Defender, “Tim
  Archer” → Tom Archer); nothing is suggested when two books are about as likely. **Use** fills
  in what is still empty (title, author, cover, description, series, year…; the reader as heard)
  and Undo takes it back; **Not This Book** sets it aside.
- New: once the book is complete (every disc ripped and heard) and its suggested book is used,
  a catalogue's chapter names for the recording as long as the book (within 2%) are offered
  beside it. **Use Chapters** puts them on the chapters heard when there are as many, else on the
  book's chapters, else cuts the book at their times.
- The side panel's box is now called “Detected from book”, and its buttons Fill In as Detected
  and Use as Detected; it no longer explains how the details were found, only asks to check
  the names' spelling.
- New: Settings → Book Info → “Detect the title, author and reader from the start of a book”,
  on unless turned off. Off, analysing a book doesn't look for them, and nothing detected
  before is shown, looked up or filled in. “Check names heard at the start of a book against
  the catalogues” is now the option under it, “Also look the book up in the catalogues”.
- Tried on the starts of 94 English and 36 Finnish audiobooks: of those whose title was heard,
  76 of 81 English and 24 of 33 Finnish books are found, none wrongly.
- Read the start of more English audiobooks right: “written and read by”, initials, “A Novel”,
  “Book one of …”, a cassette's side, the copyright notice, names heard in lowercase.

### Chapters named with their own titles
- New: where the reader says a title after the chapter number (“Chapter one. Reenlisting.”),
  the chapter is named with it: “Chapter 1: Reenlisting”. The title is the words between the
  heading and the long pause before the text begins; a chapter that goes straight into its text
  has none. Titles are only used in a book where most chapters have one, and Chapters Found has
  a tick box to leave them out. They are written as the Mac heard them.
- A book analysed before this is analysed again the next time chapters are looked for in it
  (Chapters Found has Analyse Again for those waiting there).

### Find Chapters works in the background and shows what it hears
- Changed: the app says it analyses a book, not that it listens to it, wherever it means finding
  chapters (Analysing “Title” for chapters, Analyse the Rest, Analyse the Whole Book Again):
  “listen” read as if the book were about to be played. Listen still means playing.
- Fixed: some MP3 files couldn't be listened to at all (“The operation couldn't be completed”),
  always the same ones, so a book was left with chapters missing. Every file is now read by the
  app and handed to the speech recogniser, which hears them to the end.
- Changed: the Queue lists every heading heard in a book, also once it is done, with See
  Results beside it. A book with files that couldn't be heard has Listen to the Rest in
  Chapters Found, which hears only those.
- Changed: Find Chapters no longer opens a window that listens while you wait. The book is heard
  in the background: the status display in the toolbar shows the book, how far it is and how
  many headings are heard so far (with Stop), and the Queue lists it with its progress and the
  headings as they are heard, each with its time and what the reader said.
- New: when a book is heard, the Find Chapters button in the toolbar pulses and counts the books
  heard. Clicking it opens Chapters Found: how many headings and chapters each book gets, Use as
  Chapter Marks, or Review… to look at them one by one (and to change the language or listen to
  only the start of each file). Chapters Found no longer opens by itself.
- New: a book with no language set is no longer heard in the Mac's own language. Find Chapters
  first tells its language from its sound (about 25 seconds, heard in each language whose
  speech model is on this Mac), keeps it as the book's language and says so in the status
  display. When it fits none of them, it asks which language the book is read in.

### Title, author and reader heard at the start of a book
- New: while a book is listened to for chapters, what the reader says before the first chapter
  heading is listened to as well: the title, who wrote the book and who reads it (“Save the
  Goose Girl. By … Read for you by …”). Where a book still lacks one of them, Chapters Found shows
  what was heard with a tick box to fill it in along with the chapters, and the side panel
  shows it in a box at its top (as soon as the first file is heard) with Fill In and Check
  Spelling…. Nothing already filled in is changed.
- New: “unabridged” or “abridged” said at the start fills the book's Edition the same way, when
  none is chosen yet.
- New: names heard at the start of a book are put right where they can be. They are compared,
  by their sound, with the authors and readers of your other books and with every name seen in
  the catalogues before (kept in the library's `names.json`); and the title heard is searched
  for in the catalogues, whose author closest in sound to the one heard is offered (“Niklas
  Kroon, heard as Nicholas Prune”). The name as heard stays beside it, Use as Detected goes back to
  it, and nothing is filled in until you say so. The catalogue search can be turned off in
  Settings → Book Info; only the title is sent.
- Names are written as the Mac heard them, which can be misspelt: Check Spelling… searches the
  catalogues for the title and author heard.
- English and Finnish openings are tried on real audiobooks. Swedish, Norwegian, Danish, German,
  Dutch, French, Spanish and Italian are in the table too, untried on real recordings; another
  language is one line in `OpeningSpotter.languages`.

### A sidebar, books that open in place, a checklist, and a queue you can steer
- New: a sidebar chooses what the library lists: All Books, Added This Session, and what is
  still to do: Not Created Yet, No Chapters Yet, Missing Details, each with a count. It takes the
  place of the three buttons above the list.
- New: clicking a book shows its chapters indented under it (under a row per disc for a CD set),
  with a line that says where its chapters stand: found (and whether by listening, from a
  catalogue or from the files), one per file, or not found yet, with Find Chapters… and Edit
  Chapters beside it. Each chapter has a play button that listens from there. A double-click
  still opens the book for editing.
- New: each book's row says what it still lacks (no title, no author, no cover, no chapters
  yet).
- Changed: the side panel is in parts, each with its buttons at the right of its heading:
  Details (Find Info…, More…), a Checklist of what the book has and lacks with the way to put
  each right, Discs, and Audiobook (Options…).
- New: Author, Read by, Series and Genres offer what the library's other books have as you type.
- New: the Queue shows in the window (sidebar, the toolbar's Queue button, or View → Show Queue,
  ⌥⌘U): what runs now with its progress and Stop, and everything waiting, each entry with a
  button that takes it out. Pause holds what waits (the work running now finishes; a batch of
  books stops after the book being made) and Resume lets it go on; Clear empties what waits.
- Changed: the play controls are at the bottom of the window, and the list scrolls under the
  toolbar with a solid edge, so rows don't show through its buttons.

### A window that follows the Mac's design guidelines
- Changed: the toolbar is made of the system's own buttons. Add Files, Add Music, Import CD and
  Eject sit together on the left, the status display in the middle, and the Queue (with a count
  badge), Find Chapters and Create Audiobook on the right. Create Audiobook is the one tinted
  button. An open book has a Back button in the toolbar.
- Changed: an open book's Rename, Join, Split and Remove are ordinary buttons in a slim bar above
  its chapters, in place of the large icon buttons.
- Changed: Show/Hide Book Details and Show/Hide Chapter Details are in the View menu.
- Changed: Settings → CDs looks like the other panes (grouped, with headings), the panes are as
  tall as what they hold, and labels beside switches and menus no longer end in a colon.
- Changed: empty lists (an empty library, no search results, no covers) use the system's
  empty-state look, and say what to do next.
- Fixed: tooltips named shortcuts that no longer exist (⌘7, ⌘8, ⌘9, ⌘[ and ⌘]); they now name
  the ones in the menus.
- Fixed: VoiceOver names for buttons and fields that had only a picture or no label (play
  controls, tick boxes in lists, the plugin and drive lists), and the discs in the side panel can
  be reached from the keyboard.

### Several books at once, and a Queue
- New: select several books and choose Find Chapters in N Books (toolbar, Book menu, right-click,
  or the side panel); they are heard one after another in the background, beside rips and
  audiobooks being made. When they are done, Chapters Found lists every book with the headings
  heard and how many chapters each becomes: Use for N Books applies them all in one step (one
  Undo takes it back), Review… looks at one book first.
- New: the Queue button beside the status display shows what is running and what waits (books to
  be created, books being heard, chapters found, files to add), and each waiting book can be
  taken out.
- Create N Audiobooks already made several selected books in turn; the side panel now offers it
  beside Find Chapters in N Books.

### Chapters found while ripping, parts that start with a chapter
- New: each audiobook disc is heard for chapter headings as soon as it is ripped, while the next
  disc goes in. When the set is complete the status line (and a notification) says how many were
  heard, and Find Chapters shows them at once, ready for Use as Chapter Marks; Listen Again hears
  the whole book afresh. Switch it off in Settings → CDs (or on the drive watcher's page).
- Changed: with Split at File Ends, a part that would start half a minute (or a few minutes)
  before a chapter now starts at the chapter instead, as long as the parts still fit, so a slow
  player doesn't start a chapter in the wrong file. With chapters far apart, parts are cut at the
  file end as before.

### One book or several in an added folder
- Fixed: a folder of ripped CDs could come in as two or more books. Folders side by side that
  are the discs of one book now become one book: discs named or tagged with a disc number
  ("Myrskylyhty CD1", "Myrskylyhty: romaani CD 2"), numbered folders one CD long, and CD rips with no
  names of their own ("Untitled - 21-03-06 (2)", "Unknown Album (…)"), even when they were
  ripped in two sessions into two folders. The book is named after what the discs share, else
  the folder holding them.
- Folders that are books of their own stay apart: whole books that differ by a number
  ("Starfall 1", "Starfall 2"), a series' books, two books' discs in one folder, different
  authors, music albums.
- The same goes for folders found in the library folder.
- Identical copies of a file in one folder (like "01 Track 1 2.mp3" beside "01 Track 1.mp3")
  are left out, and the status line says how many.

### Find Chapters by Listening
- New: Find Chapters in the toolbar (beside Create Audiobook, for the selected book), in the
  book's details panel, the library's right-click menu, the open book's bar and Audiobook → Find
  Chapters by Listening… (⇧⌘L). The Mac's own
  speech recognition hears the book and finds where the reader says "Chapter 3", "Part Two",
  "Luku kaksi", "Prologue" and the like, in 68 languages; the book never leaves the Mac.
- It starts listening when the window opens, then shows each heading's time, name (editable,
  with a tick) and what the reader said there, under column headings and asks once: Use as Chapter Marks re-cuts the book at those times; Undo brings
  the old chapters back.
- Headings appear in the list as soon as they are heard, so you can see it working and Stop it
  when they look wrong; Stop keeps what was found so far, ready to use.
- A chapter mentioned in the middle of a sentence isn't taken; a heading the recogniser writes
  with a comma after it ("Chapter 8, The road…") is.
- A chapter number said on its own ("Yksi.", "Kaksi.", as many Finnish readers do instead of
  "Luku yksi") is found when a long pause comes before it and the numbers run in order; it is
  named "Luku 2" (or the book language's word for chapter). Ordinals now go up to 99 in English
  and Finnish ("Kolmastoista luku" → "13. luku"). The whole book is heard (an hour
  of it in under a minute on this Mac), or only the first minute of each file.

### Parts slider
- New: Audiobook Options has a Parts slider in place of Longest Part, with a small | and a number
  at each stop, to make the book into 2, 3, 4 or more files of about the same length.
- By default the book's length chooses: up to 14 hours one file, 25 two, 35 three, 50 four. It
  never goes below what players allow (a 14 hour book at 44.1 kHz needs two).
- The slider grows with the book (parts of 3 hours or more): a 13 hour book goes up to 4.
- Fixed: choosing a quality changed nothing when the files could be kept as they are; the book
  is now made in the chosen quality unless the files already are it (Same as Source still keeps
  AAC files). The notes under Quality and Parts show the bit rate, the longest part it allows
  and its size, and Files shows about how large the book will be.

### Fixes and additions from ripping a whole set
- Fixed: "already ripped" for discs that weren't, or whose files were deleted. A disc now counts
  as ripped only while its files are there; ripping it again replaces its old tracks.
- Fixed: discs taken in random order were taken for discs already done. Disc information that
  names the book a little differently still belongs to it; when a disc's number can't be told,
  the window asks.
- New: a Disc information menu in Import CD with "Don't Use Disc Information", remembered per disc.
- New: an Audiobook / Music switch with its own quality and lossless settings for each.
- New: in the library, a triangle to show a book's discs and an arrow to open it, a bar showing
  how much of a set is ripped, and a traffic light per disc from its rip checks.
- New: play controls (previous, back 15 s, play/pause, forward 15 s, next) above the library and
  the open book, with the selection's bit rate, mono or stereo and sample rate; a play button on
  each disc. The Show/Hide Details button is gone (⌘I still works).
- Changed: the status display while ripping says "Disc x of y · Track n of m".
- Fixed: the longest part is 13.5 hours at 44.1 kHz and 18.5 hours at 32 kHz (was rounded down
  to whole hours); quality menus show bit rates.
- Fixed: drives are checked at every start and when a disc goes in, so a new drive's read offset
  is looked up (once, then remembered).
- Fixed: notifications are asked for at start; when macOS has them off, Settings says so.
- Changed: closing the window quits the app. The example plugins are no longer in the app.
- New: the drive watcher, which rips and ejects every CD that goes in, from the menu bar, with a
  settings page in the browser that only this Mac can open (`--headless`).

### The library
- One library instead of project files: a folder (by default `~/Music/Audiobook Maker`, set in
  Settings → CDs) with an `Author/Title` folder per book, a `CD 01` folder per disc and the
  book's details in `book.json`. Changes are written by themselves; there is no Save.
  Folders of audio put into the library by hand become books.
- An iTunes-like window: a status display in the toolbar with ⏺ Import and ⏏ Eject beside it,
  a browser of Author → Book → Disc → Track, a side panel with the book's details, and
  Create Audiobook. Books waiting to be made go in a queue.
- Removed books' folders go to the Trash when the app quits; until then Undo brings them back.
- Files added while a disc rips or a book is made wait their turn ("2 more to add after this")
  instead of being ignored; big folders no longer freeze the window.
- Quitting while a disc rips keeps what is ripped: the disc continues where it stopped when it
  goes back in (also after the app stopped running). Quitting while a book is made asks first and
  stops it cleanly.
- Only one copy of the app writes a library at a time; a second copy opens it read-only and
  says so. After a crash, the library opens normally at once on the same Mac.

### CDs
- Discs are recognised: the disc ID was calculated wrongly before (the lead-in was counted
  twice), so no lookup service knew any disc.
- Inserting a disc works it out at once (table of contents, lookups, the book's CD sets in
  Finna, a large cover from Suomalainen Kirjakauppa). ⏺ opens a small window with every detail
  editable (title, author, reader, disc n of N, edition, book); Import closes it.
- The next disc of a set rips by itself; discs can go in in any order, and sets in several boxes
  are understood. A notification says when a disc is done.
- An unreadable track is skipped and the rest still come in; Stop drops the half-ripped disc
  (and, new, leaves no empty folders behind).
- New: Track Length Check warns when a ripped track is shorter than the disc says (a read error
  the drive gave up on).
- New: AccurateRip check. After each disc, every track is compared with other people's rips of
  the same disc (accuraterip.com); the status line says how many tracks are accurate, and a
  track that differs is reported. Works for AAC rips too, as the tracks are checked as read.
  The drive's read offset is found by itself (from AccurateRip's list or from the disc).
- New: Careful CD Reader, for scratched or worn discs (switch it on in General → Plugins): reads
  each track twice and compares, re-reading spots that differ until two readings agree, and
  reports spots that never do. A track AccurateRip confirms after the first reading isn't read
  again, so discs it knows rip about as fast as normally.

### Covers
- Choose Cover in the side panel: every cover the cover plugins find (AudioSilo, Apple Books,
  Open Library, Finna, Suomalainen Kirjakauppa), best first, with size and source.
- The CD import picks the best cover by itself (large and square) once the CD set is known.
- Use a picture of your own (a scan, a photo): drag it onto the cover, double-click the cover,
  or Choose Cover → Choose a Picture….
- Large covers and chapter pictures are scaled down as they come in, to 1500 × 1500 at most by
  default (Settings → General); photos are turned upright.
- Finna and Suomalainen Kirjakauppa are a Finnish add-on of their own; turn them off in
  General → Plugins when you don't need them.

### Creating audiobooks
- Clearer wording throughout: long books are "Split at File Ends", "Split at Chapter Ends",
  "Equal Parts" or "One File per Chapter", up to a "Longest Part"; "Keep files as they are"
  joins files without encoding them again; the formats are "Audiobook (.m4b)" and "Music
  (.m4a)"; Settings, the Import CD window and messages use plain words too, and the output
  plugins are "Send to Books" and "Send to Music".
- Mac-style shortcuts: ⌘O Add Files, ⌥⌘M Add Music Selection, ⇧⌘I Import CD, ⌘J Join,
  ⇧⌘J Split, ⌘E Create Audiobook, ⇧⌘E Create All Not Yet Created.
- New quality choices made for spoken word: Same as Source, Stereo, Stereo (Smaller Files), Mono,
  Mono (Smaller Files) and Custom. Books keep the settings they have.
- Long books are always split into parts of about the same length (the fewest the target
  allows); the "Make parts about the same length" switch is gone.
- Rename Chapters uses readable placeholders: "Chapter {number} of {count}: {name}". Patterns
  you saved are converted.
- A disc added to a set is ripped in the same format as the set's other discs, so the book can
  be created without encoding again.
- Dates in the files are written in the standard form (2008-03-07); covers aren't compressed
  again when the audiobook is created.
- Parts are about 15 hours by default, split into equal parts at track ends, and never over the
  MP4 sample limit (13 h at 44.1 kHz, 18 h at 32 kHz) or 4 GB.
- The free-space check counts what writing really needs on each disk the books go to, and runs
  before any folder is made.
- Progress updates about ten times a second instead of hundreds of thousands of times.

### Plugins
- The app's features are plugins: CD reading, disc databases, rip checks, five book catalogues,
  CD set finders, the Music selection, Add to Books, Add to Music. Settings → General → Plugins
  lists them with their version and a switch; a plugin's settings appear in its own Settings tab.
- Three example plugins, off until switched on: Number Chapters, Chapter List File, My Book List.
- How to write one: `docs/plugins/`.

### Under the hood
- Clearer names in the code (library instead of project, create instead of build), with no change
  to saved libraries or settings.
- Swift 6 language mode throughout, which found and fixed a data race in Stop.
- The core (books, planning, library, lookups, plugin API) uses Foundation only and builds and
  passes its tests on Linux (`make test-linux`); Mac code is in `PlatformMac` and `MacPlugins`.
- The project files' Save, Save As, untitled packages and autosave timer (and its two settings)
  are gone.

### Removed settings
- File → Import Project… and the `.abmaker` project file of the first version: the library and
  each book's `book.json` replaced them, and no project files were left to import.
- General → "Autosave every N minutes" and "Autosave after importing CDs": the library writes
  itself after every change.
- Output → "Add to Books" and "Add to Music" moved to Output → After creating, as plugins (your
  choices were kept).
