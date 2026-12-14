# The library

The library is where books are worked on until they become audiobooks. On the disc, it is a
folder like the one iTunes kept for music: one folder per author, one per book inside it, and in
each book's folder its audio (CD rips in `CD 1`, `CD 2`…) and a file with its details and
chapters. On the Mac you choose the folder in [Settings → General](settings.md#general). On the
web page the library lives on the server. Folders of audio you put in the library folder by
hand become books too.

| Mac | Web page |
|---|---|
| ![The Mac library](images/mac-library.png) | ![The web library](images/web-library.png) |

## The window

The window has three parts, from left to right:

- **The sidebar**: the whole library, the To Do lists and the queue (on the web page also Check
  Library and Settings). See [The sidebar](#the-sidebar).
- **The books**: as cover cards or as a list, grouped by author, series or reader. See
  [Cards and the list](#cards-and-the-list).
- **The book panel**: the selected book's cover, checklist and details. See
  [The book panel](#the-book-panel).

The player sits at the foot of the window. See [The player](#the-player).

On the Mac, the window's name is the library's name and its folder is shown under it. If another
copy of SonusLibri has the same library open, this window is **Read only** and the middle of the
toolbar says which computer has it open. On the web page, a message says which computer has it
open, and that changes aren't saved and discs can't be imported. The server works on the
library again once it is restarted after the other copy has closed it.

On the web page, the sidebar and the book panel hide themselves in a narrow window. The
**Sidebar** and **Details** buttons in the toolbar show or hide them.

### The toolbar

On the Mac the toolbar is, from left to right:

| Button | What it does |
|---|---|
| **Library** (back arrow) | Shown only while a book is open. Goes back to the library (⌘↑, or ⌥⌘[) |
| **Add Files** | Adds audio files or folders. With a book open, they go into that book. See [Add Files](adding-and-reviewing.md#add-files) |
| **Add Music** | Adds the tracks selected in the Music app. Shown only while the Music Selection add-on is on in Settings |
| **Import CD** | Opens the CD import. See [Importing a disc](cds.md#import-cd) |
| **Eject** | Ejects the disc that is not being ripped. Greyed when there is no such disc |
| The status display | See below |
| **Queue** | Shows or hides the queue. The number on it counts what is being done and what waits. See [The queue](making-audiobooks.md#queue) |
| **Find Chapters** | Listens to the selected books in the background for their chapter headings. While books wait for [Review](adding-and-reviewing.md#review), the button reads **3 to Review**, pulses, and opens Review instead |
| **Send** | Sends the selected books' audiobooks to a server. Shown only once a server is set up. With several servers it is a menu that asks which. See [Sending to a server](making-audiobooks.md#send-to-server) |
| **Create Audiobook** | Makes the selected books into audiobooks. With several selected it reads **Create 3 Audiobooks**. While other work runs, the books wait in the queue. It is the one tinted button when making the audiobook is the next step for every selected book |
| **Book Details** | Shows or hides the book panel |
| The search field | See [Search](#search) |

On the Mac, in a narrow window the buttons show their symbols only. **View → Customize Toolbar…**
lets you choose which buttons show and in what order. **View → Show Sidebar** and **Hide
Sidebar** show and hide the sidebar.

On the web page the toolbar is: **Sidebar**; **Add Files**; **Import CD** (a **1** on it means a
disc is in the drive); **Eject** (shown once the server knows a drive); the status display;
**Find Chapters**; **Create Audiobook**; **Details**; and the search field. **Find Chapters** is
greyed when no book is selected or when the server has no speech recogniser switched on (the
button's tooltip says why). **Create Audiobook** is greyed until a selected book has audio. The
web page has no **Send** button in the toolbar: sending is in the book panel.

### The status display

In the middle of the toolbar a status display says what is going on.

On the Mac, with nothing running it reads **Audiobook Library**, and under it the number of books
and their hours, with "created", "waiting" and "queue paused" added when they apply. While
something runs, it shows what (ripping, creating, adding, analysing a book for chapters), the
step, a bar, the time left and a stop button (**✕**). With two discs ripping at once it shows a line
and a bar for each, and the stop button asks which to stop. When work has just finished, it says
what was done; click it to show the made files in the Finder.

On the web page the same place shows the rip (click it to see the import), or the work under
way with its stop button, or the book being listened to with its percentage and a button to stop
listening, or the last thing done.

## The sidebar

The sidebar chooses which books the window lists. Each list shows how many books it holds.

**Library**

| List | What it holds |
|---|---|
| **All Books** | Every book |
| **Added This Session** | Books added since SonusLibri was opened (on the web page, since the server started) |
| **Audiobooks** | Books made into audiobooks. On the Mac, it also holds audiobooks you made earlier and added with **Audiobook → Add Made Audiobooks…** (see [Adding made audiobooks](adding-and-reviewing.md#adding-made-audiobooks-mac)) |

### The To Do lists

Each list holds the books that still need something. A book leaves a list by itself once what it
needed is done.

| List | The books in it | What to do |
|---|---|---|
| **To Review** | Books analysed in the background, whose findings (the book recognised, chapters heard, a catalogue's chapter list) wait for you | Open **Review** and go through them |
| **Not Created Yet** | Books never made into an audiobook | **Create Audiobook** |
| **No Chapters Yet** | Books that are still the CD tracks or the one long file they came as, and books whose found chapters wait for Review | **Find Chapters**, or **Review** |
| **Missing Basics** | Books without a title, an author or a cover | Type them, **Fetch Metadata**, or **Choose Cover** |
| **Missing Details** | Books without a reader, genres, a year or a description | **Fetch Metadata** |

An empty list says why it is empty, for example "Every book has its chapters", with a button
**Show All Books**.

**Activity**

| Item | What it does |
|---|---|
| **Queue** | Shows the books waiting to be made and the one being made. It reads **Queue (Paused)** while the queue is paused. See [The queue](making-audiobooks.md#queue) |

On the web page, the foot of the sidebar also has **Check Library** (see
[Check Library](adding-and-reviewing.md#check-library)), **Settings**, and **Sign Out** when the
server asks for a password.

On the Mac, Check Library and Settings are **File → Check Library…** and **SonusLibri →
Settings…** (⌘,).

## Cards and the list

Above the books there are two switches.

| Switch | What it does |
|---|---|
| **Group by**: **Authors**, **Series**, **Readers** | Puts the books under headings. Authors and readers are filed by surname (A to Z), the unknown heading last. A series lists its books in order. On the Mac, a series with a gap says so beside its name, for example "book 3 missing". On the Mac, **View → By Author**, **By Series** and **By Reader** do the same. The default is **Authors** |
| **Show as**: cards or a list | Cards show big covers; the list shows more books at once. On the Mac, **View → as Grid** and **as List** do the same. The default is cards |

Both choices are kept for next time. On the web page they are kept by the browser.

The web page also has **New Book** here, which adds an empty book to put files or a CD in. A book
with no audio and no title is not listed until it has one or the other.

On the Mac, when the library is empty, the window says how to start: insert a CD, drag audio
files or folders in, or add the tracks selected in Music, with the buttons **Choose Files…** and
**Import CD…**.

On the web page, when the library is empty, the window says **Start with a book** and has an
**Add Files** button.

### Cards

A card shows the cover (a letter on a plain square when there is none), the title, the author,
the series ("Harbour Lights, Book 1 of 3") or, when the library is grouped by reader, the reader,
and a line with the chapters and the length ("4 chapters · 2:48:00"). On the Mac, a book with no author shows "Unknown Author" on its card.
On the web page, its card shows **No Author**.

Under the text are four buttons for what a finished audiobook needs.

On the Mac they are round and you can click them:

| Button | Green when | A click opens |
|---|---|---|
| Details | The book has a title and an author | **Fetch Metadata** |
| Cover | It has a cover | **Choose Cover** |
| Chapters | It has real chapters | **Find Chapters**, **Review** or **Edit Chapters**, whichever the book is ready for |
| Audiobook | It has been made and is up to date | **Create Audiobook** |

On the Mac, a small mark on a button's corner says the same without colour: a tick when the part is done, a
half circle when it is done with something still to add (a named book without its reader or
year), and a dot when something waits for your yes (chapters found, to review). Hold the pointer
over a button to read what it says about this book.

On the Mac, a book with no title or no author also has a **Fetch Metadata** button on its cover,
as long as it is not being prepared and nothing waits in Review.

A CD set that is not all ripped shows a bar
on its cover and, in the list, "3 of 11 discs": do not make an audiobook of a half-ripped set.

On the web page the four marks (**Details**, **Cover**, **Chapters**, **Audiobook**) are shown
but are not buttons. Each is done, partly done, the next step, or not done yet; the tooltip says
which. Each card also has a **✕** that removes the book (see [Removing books](#removing-books)).

### The list

On the Mac each row shows a triangle that unfolds the chapters, the cover, the title, a line with
the author, reader and series (leaving out the one the books are grouped by), what the book
holds ("11 CDs · 24 chapters"), what it still lacks ("No cover and 1 more", in quiet text with
an orange mark), or when only nice-to-have details are missing, which ones ("No reader or year").
At the right are the length and where the book stands: **Analysing**, **Waiting to be analysed**,
**Review…**, **Waiting**, "Created" with the date, or what changed since it was made.

On the web page the list has the columns cover, **Title**, **Author**, **Read by**, **Chapters**,
**Length** and **Next** (what the book needs next: **Being made**, **In the queue**, a step such
as **Create Audiobook**, or **Done**), and a **✕** that removes the book.

### Unfolding a card's chapters

Click the line with the chapters and length ("4 chapters · 2:48:00 ⌄") on a card, or press Space
with the card selected, to see the book's chapters in a panel under its row of cards. Each chapter
has a play button that listens from there; a CD set is shown under a row for each disc, with its
traffic light (green: ripped without problems; yellow: a few doubtful tracks; red: sound
missing or unreadable). A point on the panel shows which card it belongs to. Click another card
and the panel moves to it. On the Mac, double-clicking a chapter opens the book at it.

The panel's header says where the chapters stand and has the button for the next step
(**Find Chapters**, **Review…** or **Edit Chapters**) and a **✕** that closes the panel. For a book
whose found chapters wait for Review, the panel lists those chapters with their start times
instead, and has **Don't Use**, which puts them away (**Find Chapters** brings them back), and
**Review…**.

Press Space again to fold the panel. On the web page Escape folds it too. On the Mac, in the
list, the triangle at the left of a row does the same, and selecting one book unfolds its chapters.
On the web page, in the list, the chapter count in the **Chapters** column unfolds them.

### Choosing books

- A click selects a book.
- On the Mac, ⌘-click adds a book to the selection or takes it out. On the web page, Ctrl-click
  adds a book to the selection or takes it out.
- ⇧-click selects every book from the last one selected to the one clicked.
- On the Mac, ⌘A selects every book the list shows, and **Edit → Deselect All** (⌘D) clears the
  selection. On the web page, Ctrl-A selects every book the list shows. A click on the empty
  space between the cards clears the selection too (on the web page, so does Escape).
- The arrow keys move between books.

With several books selected, the toolbar and the menus act on all of them: **Find Chapters in 3
Books**, **Create 3 Audiobooks**. On the Mac, the book panel then shows "3 Books Selected" with the buttons
**Create 3 Audiobooks** and **Find Chapters in 3 Books**. On the web page, the book panel then
shows "3 Books Selected" with the buttons **Create Audiobooks** and **Remove**.

### Search

On the Mac, press ⌘F (**Edit → Find in Library**) or click the search field in the toolbar,
which says "Title, author, reader, series". A book is listed when every word you typed is in its
title, author, reader, series or description, whatever the case or accents. Beside the **Show as** switch it
says how many books were found. If you are looking at the queue or an open book, ⌘F goes back to the
library first.

On the web page, the search field in the toolbar says "Title, author, reader, series". A book is
listed when every word you typed is in its title, author, reader or series, whatever the case or
accents. There is no key for it.

### Opening a book

On the Mac, double-click a book, or press Return, or choose **Audiobook → Open Book** (⌘↓). On the
web page, double-click it or press Enter. See [A book's page](#a-books-page).

### The right-click menu

On the Mac, a right-click on a book gives the book menu, which acts on all selected books if the
book is one of them (see [Right-click](shortcuts.md#right-click)). The web page has no right-click
menu: its commands are buttons on the book, in the book panel and on the book's page.

## The book panel

![The book panel on the Mac, beside a book's chapters](images/mac-book.png)

The panel at the right shows the selected book. On the Mac, the toolbar's **Book Details** button
or **View → Hide Book Details** (⌥⌘I) hides it. On the web page, the **Details** button hides it.
It also hides while the queue shows, and while the library is empty. With no book selected the
panel says so.

From the top:

- **The next step**: the one tinted button at the top of the panel, which stays in view however far
  the panel is scrolled. It is **Review…** while something found for the book waits, then
  **Fetch Metadata…** while the title or author is missing, then **Choose Cover…**, **Find
  Chapters**, and then **Create Audiobook** (or **Update Audiobook Details** when only a made
  audiobook's details changed). On the Mac, for a book that already is an M4B it is **Mark as
  Complete…**, and later **Update Original Files…**. It goes away when nothing is left to do, and
  while the book is being prepared, analysed or waiting in the queue.
- **The cover**, with the title, author, and a line "2:48:00 · 4 chapters · 2 CDs".
- **Checklist**.
- **Details**.
- **Discs**, for a book ripped from CDs.
- **Audiobook**.

### The cover

On the Mac, drag a picture onto the cover, or double-click it to choose a file. A right-click gives
**Choose Cover…** (the covers the catalogues and bookshops have), **Choose Image…** (a file),
**Paste** and **Delete**. You can also click the cover and press Delete. Audio files, folders or
playlists dropped on the cover are added to this book.

On the web page, click the cover to choose a JPEG or PNG picture, or drop one on it. **Remove
Cover** under the title takes it away. **Choose Cover…** in the checklist opens the same file
choice; to see the catalogues' covers, use **Fetch Metadata…**.

### Checklist

The checklist has a line for each thing a finished audiobook needs, with a mark and, at the end of
the line, the way to put it right.

| Line | What it says | The link |
|---|---|---|
| Title and author | "Title and author", or what is missing: "No title", "No author" | **Fetch Metadata…** |
| Cover | "Cover" or "No cover" | **Choose Cover…** |
| Other details | What would complete the book, for example "No reader, genres, year or description". Not needed to make the book, so never orange | **Fetch Metadata…** (shown here only when the title and author are there) |
| Chapters | Where the chapters stand: "4 chapters, found by analysing the book", "4 chapters, one per file", "No chapters yet: 4 CD tracks", "Ready to review: details and chapters" | **Find**, **Review…** or **Edit** |
| Discs | For CD sets: "All 2 discs ripped", or "1 of 2 discs ripped; still to go:" and the missing discs | none |
| The audiobook | **Not an M4B yet**, **Waiting in the queue to be made into an M4B**, "M4B made" with the date, **Already an M4B**, "Complete" with the date, or what changed since it was made | **Create**, **Create Again**, **Update**, **Update…**, **Mark as Complete…** |

The marks: a green tick is done; an orange exclamation mark needs attention; a half circle is done
with something still to add; an empty circle is not done; a clock is waiting; a waveform is
being analysed or waits for you in Review. Colour is never the only sign.

**Update** writes the changed details into the audiobook's files without making it again.
**Create Again** makes it again. **Mark as Complete…** and **Update…** are for books that were
added as M4B files: they write the details into those files, keeping the audio as it is. The web
page does not offer **Mark as Complete…**.

On the Mac, a book prepared before Review existed gets one more line under the checklist:
"Ready to review: details and chapters", with **Review…**. Nothing is filled in from there.

### Details

| Field | What it holds |
|---|---|
| **Title** | The book's title |
| **Author** | The author. On the Mac, other authors in your library are suggested as you type |
| **Read by** | The reader |
| **Series** | The series, the book's number in it, and "of" how many books it has |
| **Genres** | Tags. Type a genre and press Return (on the web page also a comma) to add it; the ✕ on a tag, or Backspace on an empty field, takes it away |
| **Year** | The year of the recording or book |
| **Language** | The language the book is read in. **Not Set** leaves it open |
| **Edition** | **Not Set**, **Unabridged** or **Abridged** |
| **Description** | A text about the book |

On the Mac, each change is saved as you type. On the web page, each change is saved when you
leave the field or choose a value. **Undo** takes a change back. Under the fields a line says which details came from
which catalogue or from analysing the book. **Fetch Metadata…** (on the web page, a link at the
top of the section) looks the book up. See [Fetch Metadata](metadata.md#fetch-metadata).

### Discs

For a CD set, one line for each disc: its traffic light, its name, the first note from the rip
checks and its length (on the Mac, also its loudness). On the Mac, a click opens the book at that disc.

### Audiobook

| Line | What it shows |
|---|---|
| **Length** | The book's total length |
| **Files** | How many files it will be made into (a long book can be cut into parts) |
| **Quality** | The sound quality it will be made with |
| **Size** | About how large the audiobook will be |

On the Mac, **Options…** at the top of the section opens
[Audiobook Options](making-audiobooks.md#audiobook-options). A small **Update Original Files…**
button writes the details into the files the book was added from, when they are M4B files.

On the web page the section holds the options themselves (format, quality, files, loudness), the made
files to download, and **Send to** a server once one is set up.

## A book's page

A book's own page lists its chapters and the files they are made of, to rename, order, join, split
and listen to. It is where you correct what the analysis got wrong. See [Chapters](chapters.md).

![A book's chapters on the web page](images/web-book.png)

The back arrow at the top left (on the Mac also ⌘↑) returns to the library. On the web page the
book's page also has **Undo** and **Redo** arrows at the top right. The book panel stays at the
right, with the same book.

## The player

On the Mac the player is a bar at the foot of the window. It shows once a book with audio is
selected, or while something plays. From left to right: the cover, then these buttons:

| Button | What it does |
|---|---|
| Previous track | Goes to the start of this track, or to the previous one |
| Back 15 seconds | Skips back |
| Play / Pause | Plays the selection from its first track: a book, a disc or the tracks selected in a book's page |
| Forward 15 seconds | Skips ahead |
| Next track | Goes to the next track |

On the Mac, beside them are the title, a line such as "Track 3 of 12 · Chapter 3", and a slider with the time
played and the time left. At the right is the audio's format (kind, bit rate, mono or stereo, sample
rate). If something else is playing than what is selected, the bar says "Playing:" and the book's
name, and the play button plays the selection instead. The sound stops when the window closes.

On the web page the player appears when you press a play button on a chapter. It shows the cover,
the chapter and the book (click them to open the book's chapters), then **Previous chapter**,
**Back 15 seconds**, **Play** or **Pause**, **Forward 30 seconds** and **Next chapter**, a slider with
the time in the book, and a **Close** button. A problem with the sound is shown in red beside the
slider.

## Removing books

On the Mac, select the books and press Delete, or choose **Audiobook → Remove…** (⌘⌫), or
right-click and choose **Remove from Library…**. SonusLibri asks "Remove “The Lantern Road” from
the library?" (or "Remove 3 books from the library?"). The question carries up to two ticks:

| Tick | What it does |
|---|---|
| **Move its audio in the library to the Trash** | On by default. Takes the library's own copy of the audio away. Untick it to keep that audio on disk. Shown when the books have audio in the library |
| **Also move the audiobook to the Trash** | Off by default. Moves the audiobook made from the book too. Shown when the made audiobook is still where it was made |

On the Mac, choose **Remove** or **Cancel**. The files go to the Trash only when you quit SonusLibri; until then
**Undo** (⌘Z) brings the books back. Files you added from elsewhere are not touched.

On the web page, press Delete or Backspace with books selected, click the **✕** on a card or row,
or use **Remove** in the book panel. It asks "Remove “The Lantern Road” from the library?" and
says that the audio in the library is deleted, that an audiobook made of it stays where it is,
and that you can undo this for ten minutes. After **Remove**, a line at the foot of the window
says "Removed “The Lantern Road”." with an **Undo** button for a few seconds.

## Undo

Every change to a book is one step of **Undo** and **Redo**: details, chapters, covers, removing
a book, and what Review gives a book. SonusLibri keeps the last 100 steps.

On the Mac use **Edit → Undo** (⌘Z) and **Redo** (⇧⌘Z). On the web page there are no keys for it:
use the **Undo** and **Redo** arrows at the top right of a book's page, or the **Undo** button on
the line that follows a removal.
