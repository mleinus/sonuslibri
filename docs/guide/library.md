# The library

Books stay in the library while you work on them, and after they are made into audiobooks. On
disk it is a folder per author with a folder per book inside. Folders of audio you put there
yourself become books too.

| Mac | Web page |
|---|---|
| ![The Mac library](images/mac-library.png) | ![The web library](images/web-library.png) |

## The window

- [The sidebar](#the-sidebar) chooses which books are listed.
- [The books](#cards-and-the-list) are in the middle, as cards or a list.
- [The book panel](#the-book-panel) at the right shows the selected book.
- [The player](#the-player) is at the bottom.

Only one copy of SonusLibri can change a library at a time. A second one is **Read only**: it can't
save changes or import discs. On the web page, restart the server once the other copy has closed
the library.

### The toolbar

On the Mac the toolbar has:

| Button | What it does |
|---|---|
| **Library** (back arrow) | Returns from an open book |
| **Add Files** | [Adds audio files](adding-and-reviewing.md#add-files), into the open book if there is one |
| **Add Music** | Adds the tracks selected in the Music app |
| **Import CD** | Opens [Import CD](cds.md#import-cd) |
| **Eject** | Ejects the disc that isn't being ripped |
| **Queue** | Shows [the queue](making-audiobooks.md#queue). The number counts what runs and waits |
| **Find Chapters** | [Listens for chapter headings](chapters.md#find-chapters). While books wait for review it reads **3 to Review** and opens [Review](adding-and-reviewing.md#review) |
| **Send** | [Sends the audiobooks to a server](making-audiobooks.md#send-to-server), once one is set up |
| **Create Audiobook** | [Makes the selected books into audiobooks](making-audiobooks.md#create-audiobook) |
| A box, a book | [Whether your servers are there](#service-icons) |
| **Book Details** | Shows or hides the book panel |

On the Mac, **View → Customize Toolbar…** changes which buttons show.

On the web page, the toolbar has **Sidebar**, **Add Files**, **Import CD** (**1** means a disc is
in), **Eject**, **Find Chapters**, **Create Audiobook** and **Details**. Rest the pointer on a grey
button to see why it is off.

### Service icons

Each server you have set up has a small icon in the toolbar: a book for Audiobookshelf. The Mac
also has a box for the SonusLibri server, and the server's page a screen for each Mac that
[shares with it](../setup-docker.md#sharing-with-a-mac).

| Icon | Meaning |
|---|---|
| Green | Connected |
| Grey, crossed out | The SonusLibri server or the Mac isn't answering. Its computer may be off, or SonusLibri closed on the Mac |
| Grey | Not checked yet. After an update macOS asks before SonusLibri may use a token: click the icon and **Check Now** |
| Red, with a mark | Something needs a look: Audiobookshelf isn't answering, or a token isn't accepted |

Click an icon to see why, to check again, or to open its settings.

### The status display

The middle of the toolbar shows what is running, the time left and a stop button. On the Mac,
click it after an audiobook is made to show the files in the Finder. On the web page, click a rip
to open its import.

It also shows what is done for others:

- **Listening for your server** (Mac): the file this Mac is [listening to for the server](chapters.md#listening-on-your-mac-web-page),
  and how far it is. To stop sharing, turn off **Listening** in Settings → Services.
- **Ripping for** *your Mac's name* (web page): the disc that Mac is [importing with this server's drive](cds.md#a-drive-on-another-computer-mac).
- A plugin's name, and what it says it is doing.

The program's own work comes first. While it has some, the rest are small icons beside it: a wave for
listening, a disc for a rip, a puzzle piece for a plugin. Click them for the details.

## The sidebar

| List | What it holds |
|---|---|
| **All Books** | Every book |
| **Added This Session** | Books added since SonusLibri was opened (on the web page, since the server started) |
| **Audiobooks** | Books made into audiobooks, and [made audiobooks you added](adding-and-reviewing.md#adding-made-audiobooks-mac) |
| **Queue** | [What is being made and what waits](making-audiobooks.md#queue) |

On the web page, **Check Library**, **Settings** and **Sign Out** are at the bottom. On the Mac,
they are **File → Check Library…** and **SonusLibri → Settings…**.

### The update notice

When there is a newer version, **Update Available** shows at the bottom of the sidebar, with the
version you have and the new one.

- **On the Mac**, click it to open the download page. Replace SonusLibri in Applications with the new one.
- **On the web page**, click it for the command that updates Docker. Copy it and run it in a terminal on
  the computer SonusLibri runs on.

To stop checking, turn off **Check for a new version once a day** in [Settings → General](settings.md#general).

### The To Do lists

A book leaves a list when what it needed is done.

| List | The books in it | What to do |
|---|---|---|
| **To Review** | Analysed books whose findings wait for you | **Review** |
| **Not Created Yet** | Books never made into an audiobook | **Create Audiobook** |
| **No Chapters Yet** | Books that still have only CD tracks or files | **Find Chapters**, or **Review** |
| **Missing Basics** | No title, author or cover | Type them, **Fetch Metadata**, or **Choose Cover** |
| **Missing Details** | No reader, genres, year or description | **Fetch Metadata** |

## Cards and the list

**Group by** files the books under **Authors**, **Series** or **Readers**. **Show as** switches
between cards and a list. On the Mac, a series with a gap says which book is missing.

On the web page, **New Book** adds an empty book to put files or a CD in.

### Cards

Four marks on each card show what a finished audiobook needs: **Details**, **Cover**, **Chapters**
and **Audiobook**. Rest the pointer on one to read its state.

On the Mac, the marks are buttons that open the next step. The sign in a mark's corner says where it
stands:

| Sign | Meaning |
|---|---|
| Tick | Done |
| Half circle | Done, with something still to add |
| Dot | Something waits for your yes |

On the web page, the card's **✕** removes the book.

A CD set that isn't complete shows a bar and "3 of 11 discs".

### The list

On the Mac, a row says what the book holds, what it lacks and where it stands. On the web page, the
**Next** column says what the book needs next.

### Unfolding a card's chapters

Click the line with the chapters and length, or press Space, to list a book's chapters under its
card. Each has a play button. On the Mac, the triangle in a list row does the same. On the web page,
click the chapter count in the list.

A CD set shows a light for each disc: see [What the checks tell you](cds.md#what-the-checks-tell-you).

When found chapters wait for review, the panel lists those instead. **Review…** opens them, and
**Don't Use** puts them away. **Find Chapters** brings them back.

### Choosing books

- Click to select a book. ⇧-click selects a run of books.
- On the Mac, ⌘-click adds or removes one, ⌘A selects all and ⌘D none. On the web
  page, Ctrl-click adds or removes one, Ctrl-A selects all and Escape none.

With several books selected, the toolbar acts on all of them.

### Search

Search finds books by title, author, reader and series. Every word you type must match; case and
accents don't matter. On the Mac, it also looks in the description, and ⌘F goes to the field.

### Opening a book

Double-click a book, or press Return, to open [its page](#a-books-page).

### The right-click menu

On the Mac, right-click a book for [its commands](shortcuts.md#right-click). The web page has
buttons instead.

## The book panel

![The book panel on the Mac, beside a book's chapters](images/mac-book.png)

The button at the top is always the book's next step, such as **Fetch Metadata…** or **Create
Audiobook**.

### The cover

On the Mac, drag a picture onto the cover, double-click it to choose a file, or right-click it for
more. On the web page, click the cover to choose a JPEG or PNG, or drop one on it. See
[Covers](metadata.md#covers).

On the Mac, audio files dropped on the cover are added to the book.

### Checklist

Each line shows one thing the audiobook needs, with a link that does it.

| Mark | Meaning |
|---|---|
| Green tick | Done |
| Half circle | Done, with something still to add |
| Orange exclamation mark | Needs attention |
| Empty circle | Not done |
| Clock | Waiting |
| Waveform | Being analysed, or waiting in Review |

After a book is made, the last line offers what fits its changes:

- **Update** writes changed details into the audiobook without making it again.
- **Create Again** makes it again.
- **Mark as Complete…** (Mac) is for a book that was added as an M4B: it
  [writes the details into that file](metadata.md#writing-details-back).

### Details

Type the title, author, reader, series, genres, year, language, edition and description, or use
[Fetch Metadata](metadata.md#fetch-metadata). Press Return after each genre.

On the Mac, changes are saved as you type. On the web page, changes are saved when you leave
the field. A line below says where each detail came from.

### Discs

For a CD set, each disc's light, length and first note from the
[rip checks](cds.md#what-the-checks-tell-you). On the Mac, click a disc to open the book at it.

### Audiobook

The length, number of files, quality and size the audiobook will have. On the Mac, **Options…**
changes them. On the web page, change them here; the made files to download and **Send to** are here
too. See [Audiobook Options](making-audiobooks.md#audiobook-options).

## A book's page

![A book's chapters on the web page](images/web-book.png)

The page lists the book's chapters and files, to rename, move, join, split and play. See
[Editing chapters](chapters.md#editing-chapters). The back arrow returns to the library.

## The player

On the Mac, the player shows when a book with audio is selected. It plays the selected book, disc or
tracks, and stops when you close the window.

On the web page, the player opens when you play a chapter. Click the cover or title in it to go to
the book's chapters.

## Removing books

On the Mac, select the books and press Delete. The question has up to two ticks:

| Tick | What it does |
|---|---|
| **Move its audio in the library to the Trash** | On at first. Untick it to keep the library's copy |
| **Also move the audiobook to the Trash** | Off at first. Removes the made audiobook too |

On the Mac, files go to the Trash when you quit SonusLibri. Until then, **Undo** brings the books
back.

On the web page, press Delete or click the **✕** on the book. This deletes the book's audio in the
library and keeps any made audiobook. You can undo it for ten minutes.

Files you added from elsewhere are never touched.

## Undo

Undo covers changes to details, chapters and covers, removing books, and what Review fills in. The
last 100 steps are kept.

On the Mac, use ⌘Z and ⇧⌘Z. On the web page, use the arrows at the top right of a book's page.
