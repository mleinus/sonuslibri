# Metadata and covers

A book's details are what players show and sort by: title, author, reader, series and its
number, genres, year, language, edition, description and cover. You can type them in the book
panel, or fetch them from catalogues.

The book panel has **Title**, **Author**, **Read by**, **Series**
(with the number in the series and how many books it has), **Genres** (type one and press
Return; genres the library already has are offered), **Year**, **Language**, **Edition**
(**Not Set**, **Unabridged** or **Abridged**) and **Description**. On the Mac, each is saved as you
type. On the web page, each is saved when you leave the field. Undo takes it back. A detail fetched from a catalogue shows which one it came
from until you change it.

## Fetch Metadata

**Fetch Metadata…** (on the Mac, ⇧⌘F; or **Fetch Metadata…** in the book's checklist) searches the
catalogues with the book's title and author. Only the words in the search field are sent.

- The **catalogue menu** beside the search field chooses which are asked: **All Catalogues**,
  or some of them ("2 of 5 Catalogues"). **Preferred Sources…** at its end opens
  [Settings → Metadata](settings.md#metadata).
- **Search** asks again with the words typed. Each result shows its cover, title, author,
  reader, length, series, year, language and the catalogue it came from.
- **Clicking a book** shows on the right what can be copied from it. It also ticks the same
  book in the other catalogues that have details this book lacks, so their details are
  combined: one gives the reader, another the larger cover. Tick or untick books to choose
  what is combined. On the Mac, ⌘-click or ⇧-click does it. On the web page, Ctrl-click or ⇧-click
  does. A line says when another catalogue has the
  book too, with nothing yours is missing.
- On the right, each detail (**Title**, **Author**, **Narrator**, **Series**, **Genres**,
  **Year**, **Language**, **Description**, **Cover**) has a menu: **Keep current** (or **Leave
  empty**), or a catalogue's value. **All selected books combined** is offered for genres. Where
  two catalogues both have a detail, the one best for it is chosen first: readers from AudioSilo,
  then Finna, then Audible; chapters from AudioSilo, then Audible; covers from Apple Books, then
  Suomalainen Kirjakauppa, then AudioSilo, then Audible; descriptions from Apple Books, then
  Suomalainen Kirjakauppa, then AudioSilo. **Take each detail from** in Settings → Metadata
  chooses another catalogue for any detail.
- **Chapters** and **Recording** at the bottom are the same as in
  [Fetch Chapters](chapters.md#fetch-chapters); the book's own chapters are kept unless you
  choose a catalogue's.
- **Use Chosen Details** replaces the book's details with the chosen ones. **Fill Missing Only**
  takes only what the book has nothing for yet and leaves the rest, and the chapters, as they
  are. A book that has its series and lacks its number gets just the number. It is off when the
  chosen books have nothing new.

One Undo takes either back.

## The catalogues

Each catalogue is a [plugin](addons.md), switched on and off in **Settings → Metadata**, with
its own settings under its switch. A catalogue that is off is never asked, by Fetch Metadata or
when a set of CDs is looked up.

| Catalogue | Good for | On at first |
|---|---|---|
| **AudioSilo** | Readers, recordings, genres, chapter names with times | yes |
| **Audible** | Readers, series numbers, covers up to 2400 pixels, chapter names with times. Has very few Finnish books | yes |
| **Apple Books** | Large covers, descriptions, publisher copyright | yes |
| **Open Library** | Printed editions: first year published, subjects, covers | yes |
| **Finna** | Finnish libraries: each audiobook edition with its reader, number of CDs, playing time, publisher, genres | yes |
| **Suomalainen Kirjakauppa** | A Finnish bookshop: details and covers of Finnish books, with publishers' descriptions and readers | yes |

No account is needed for any of them. **Audible** has one setting, **Audible store**: United
States, United Kingdom, Canada, Australia, India, Germany, France, Italy, Spain, Brazil or
Japan. Each store has a catalogue of its own, so a book sold in only one country is found in
that store. Audible is not an official service, so it may change or stop working.

## Covers

On the Mac, **Choose Cover…** (the button above the cover, in the book's checklist, or Review's
**Other Covers…**) opens **Choose a Cover**. It shows the covers the catalogues have for the
book, found by title and author and by its ISBN, each with its size and the catalogue it is
from. The best for an audiobook, large and square, is first and is ticked. Click one and
**Use Cover**, or double-click it. **Choose a Picture…** uses a file of your own: a scan, a
photo or a cover saved from a website. Give the book a title first: with none, no covers are
looked for.

On the web page, **Choose Cover…** in the checklist opens a file choice; to see the catalogues'
covers, use **Fetch Metadata…**.

Other ways to give a book its cover:

- Drag a picture onto the cover in the book panel (Mac), or double-click it to choose a file.
  On the web page, drop a JPEG or PNG on the cover or click it to choose one; **Remove Cover**
  takes it off.
- Right-click the cover (Mac): **Choose Cover…**, **Choose Image…**, **Paste**, **Delete**.
- Fetch Metadata can also take the cover, as one of the details.
- A cover inside the added files is used when the book is added.

Pictures are scaled down when they are added, keeping their shape, to the size in **Settings →
General → Pictures** (1500 × 1500 is plenty for players and phones; **Keep Them as They Are**
turns it off). Choose Cover says what the limit is. The cover is written into the audiobook as
a JPEG.

## More Info

The web page has no More Info window.

On the Mac, **More Info…** (in a book's right-click menu, and **Audiobook → More Info…**) holds
the details fewer players show:

| Field | What it holds |
|---|---|
| **Narrated by** | The reader, as in the panel |
| **Date** | A full date, with a tick to use it |
| **Copyright** | The copyright line |
| **ISBN** | The edition's ISBNs from the back of the box, separated by commas. They are tidied to thirteen digits, and Choose Cover then looks for covers by them. ISBNs aren't written into the audiobook |
| **Description** | The long description. Books and Music show only the first 255 characters in their description column; the full text is saved as the long description |
| **Comments**, **Lyrics** | Free text |
| **Encoded by**, **Encoded with** | Free text |

On the Mac, **Save** keeps the changes.

## Details from the files

With **Fill empty details from the files' own tags** on (Settings → Metadata), a book added
from files takes its title from the album, its author from the artist, its reader from the
composer, and its genre and year, if it has none of its own. Nothing you typed is replaced.

With **Detect the title, author and reader from the start of a book** on, what the reader says
at the start of the audio is offered in [Review](adding-and-reviewing.md#review).

## Writing details back

When a made audiobook's details change, the panel's bottom button becomes **Update Audiobook
Details** (on the Mac, **Update Details** in the Audiobook menu): the details and cover are written into the
made files without encoding again, which takes seconds.

For a book added from M4B or other MPEG-4 audio files:

- On the Mac, **Mark as Complete…** writes its details, and its chapters if you choose **Write Details
  and Chapters** rather than **Write Details Only**, into those M4B files, the audio copied as it
  is, and the book counts as made. The old files go to the Trash. Use **Create Audiobook**
  instead to encode again.
- **Update Original Files…** writes the details and cover into the files the book was added
  from, in the same way. On the Mac, it asks whether to write the chapters too (**Update Details
  and Chapters** or **Update Details Only**). On the web page, it always writes the chapter names
  too and can't be undone. Only AAC audio in `.m4b`, `.m4a` or `.mp4` files can be updated this way,
  and only while the files are still where they were added from; otherwise the program says why.
