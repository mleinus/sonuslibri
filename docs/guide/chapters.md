# Chapters

A book comes in as CD tracks or as files, one chapter each. Tracks are rarely chapters: a CD
track is often a few minutes cut wherever the disc needed it. This page is about making the
chapters what the reader says they are: [finding them](#find-chapters),
[checking what was found](#review-of-found-chapters), [editing](#editing-chapters),
[naming](#rename-chapters) and [comparing](#compare-chapter-names) them, and
[chapter pictures](#chapter-pictures).

## Editing chapters

On the Mac, open a book (double-click, Return, or ⌘↓) to see its chapters. On the web page, use
**Edit Chapters** to see a book's chapters. Each chapter unfolds to show its files; a CD set shows its discs
above the chapters. Every change is one step of Undo (on the Mac, ⌘Z).

| Mac | Web page |
|---|---|
| ![A book's chapters on the Mac](images/mac-book.png) | ![A book's chapters on the web page](images/web-book.png) |

| Command | What it does |
|---|---|
| Rename a chapter | Type over its name in the list (on the Mac, double-click it, or use **Name** in Chapter Details). To name many at once, use [Rename…](#rename-chapters) |
| **Join** (on the Mac, ⌘J) | Makes the selected chapters one chapter, at the first one's place |
| **Split** (on the Mac, ⇧⌘J) | Makes each file of the selected chapter a chapter of its own. Off when no selected chapter has more than one file |
| **New Chapter from Files** (web page) | Makes the selected files a chapter of their own |
| **Add Chapter Here** (web page) | While the book plays, starts a new chapter, called "New Chapter", where the sound is. Off until the book is playing |
| **Make Selection a New Book** (on the Mac, ⇧⌘B; web page: **New Book from Selection**) | Takes the selected chapters and files out into a book of their own. Useful when one disc holds the end of one book and the start of the next |
| Move | Drag chapters to another place. Drag files into another chapter. On the web page, **Move up** and **Move down** (Alt ↑ and Alt ↓) also move the selected chapters. Dropping on a row's lower half puts them after it |
| **Remove…** (on the Mac, ⌘⌫ or Delete; web page: **Remove**) | Takes the selected chapters or files out of the book |
| Play | Each chapter's play button starts the book there. On the web page, Space plays the selected chapter. On the Mac, the player at the bottom of the window plays the selection or the whole book |
| **Fetch Chapters…** | Looks up a catalogue's chapters for the book: see [Fetch Chapters](#fetch-chapters) |
| **Rename…** | See [Rename Chapters](#rename-chapters) |

On the Mac, **Show Chapter Details** (⌘I) opens a strip under the list. For one selected
chapter it shows its **Name**, **Length**, **Files**, play controls and a picture. For one file
it shows **Length**, **Chapter** and **Format**. For several, it adds up their length and
counts.

For a CD set, click a disc row to select all its tracks.

## Find Chapters

**Find Chapters** (on the Mac, ⇧⌘L; the toolbar button; or the **Find** step in a book's checklist)
analyses the book in the background to find where each chapter begins. Nothing is played aloud.
It works from what the reader says, such as "Chapter one", "Chapter 12", "Luku 3",
"Kolmastoista luku" or "Neljäs osa", and from numbered sections.

It knows how chapters are announced in these languages, both as "Chapter three" and as "Third
chapter": Arabic, Bulgarian, Catalan, Croatian, Czech, Danish, Dutch, English, Estonian, Finnish,
French, German, Greek, Hebrew, Hungarian, Icelandic, Indonesian, Italian, Latvian, Lithuanian,
Norwegian, Polish, Portuguese, Romanian, Russian, Serbian, Slovak, Slovenian, Spanish, Swedish,
Turkish, Ukrainian and Vietnamese. In Chinese, Hindi, Japanese, Korean and Thai it knows numbered
chapters. How many headings are found depends on how well the speech recognition hears the
language: with Whisper, a larger model misses fewer, most of all outside English.

Several books can be analysed one after another: select them and choose **Find Chapters in 3
Books**. They are analysed in the background, beside rips and audiobooks being made, and the
status display shows the book, the file it is on and how many headings it has found so far.
**Stop** there stops it. When a book is done it waits in
[Review](#review-of-found-chapters).

- On the **Mac** it uses the Mac's own speech recognition, which downloads a language's model
  the first time it is used, or a Whisper model chosen in
  [Settings → AI Models](settings.md#ai-models-mac). If the book's sound doesn't fit the
  languages the Mac already has, it asks **Which language is the book read in?**. Choose the
  language and **Analyse**.
- In **Docker** it uses a Whisper model, downloaded in [Settings → Tools](settings.md#tools-web-page).
  Without one, Find Chapters isn't offered, and the page says why.

The book's names are checked before they are used: a number passed over or a count that begins
again in every file is pointed out, and names are compared with the catalogue's chapter list
and with your other books.

What changes how it works (all in [Settings → Metadata](settings.md#metadata)):

| Setting | What it does |
|---|---|
| **Listen only after long pauses** | A heading is nearly always said after a pause, so only the start of each file and a short while after each pause of 2 seconds or more is heard. This takes a fraction of the time. Turn it off to hear every file whole when a book's headings are missed. On at first |
| **Prepare added books automatically** | Books you add are analysed by themselves, and wait in Review. Off, nothing runs until you choose Find Chapters |
| **Detect the title, author and reader from the start of a book** | What the reader says at the start is offered in Review |
| **Also look the book up in the catalogues** | Only the title is sent, so the book, the names' spelling and its chapter names can be offered as they are written there |

On a CD set, **Analyse each audiobook disc for chapters once it's ripped** in
[Settings → CDs](settings.md#cds) does this while the next disc goes in.

On the Mac, for a book whose reader doesn't say the headings, see
[Find Chapters from Pauses](#find-chapters-from-pauses-mac).

## Review of found chapters

When a book has been analysed, it waits in **Review** with the chapters found. The Review window
is described in [Review](adding-and-reviewing.md#review); this is its **Chapters** part. On the web
page the same choices are under **The chapters**.

It shows **This book** (its length, how its chapters stand, and how many chapters were found by
analysing) and, when a catalogue has a chapter list, the catalogue's own line with its length and
whether it is "same length" as the book or how much longer or shorter. A warning appears when
something looks wrong with the headings found, such as a gap in the numbers. A book with a
warning is never given the found chapters without your choosing them.

On the Mac, **Use** is a menu of what can be done, the best first; Return takes the first. On the
web page, there is a button for each of them, the best first. The choices that apply:

| Choice | What it does |
|---|---|
| The catalogue's names on the chapters found by analysing | The found chapters, named as the catalogue names them. Offered when the catalogue has as many chapters |
| The chapters found by analysing | The found chapters, named as the reader says them |
| The catalogue's names on your chapters | Your chapters keep their times and get the catalogue's names |
| The catalogue's chapters, times and names | The book cut at the catalogue's times, with its names. Use it only when its length matches |
| **Keep the chapters as they are** | Leaves the chapters alone |

On the Mac, **Use** (or **Use and Next** when more books wait) applies the choice together with
the title, author and details shown in Review. On the web page, choosing one applies it and opens
the book's page. One Undo takes it back.

- **Check and Change…** (**Show Fewer** to fold it) lists every heading found: a tick to **Use**
  it, **Starts at**, **Chapter name** to type over, and **What the reader said there**, so a
  wrong one shows at a glance. A heading with a warning stays unfolded. **Undo Changes** uses
  every heading again with the names as heard. On the web page, the list also has a play button
  for each heading, which starts the book two seconds before it.
- **Name chapters with the titles the reader says** (shown when the reader seems to say titles):
  names such as "Chapter 1: Reenlisting". Untick it when the words after the numbers are only the
  start of the text; the chapters are then just "Chapter 2".
- On the Mac, the **…** menu (**More about the chapters**) holds **Analyse the Rest** (when some
  files couldn't be analysed), **Analyse Again**, **Find Chapters from Pauses…** and **Don't Use
  These Chapters**, which puts the chapters found away. On the web page, **Listen Again** analyses
  the book once more and **Don't Use These** puts the chapters found away. **Find Chapters**
  brings them back.

## Find Chapters from Pauses (Mac)

For a book whose reader doesn't say the headings and that no catalogue lists:
**Audiobook → Find Chapters from Pauses…**, or the **…** menu in Review. The book's sound is
measured once (nothing is played), then the longest pauses, about a chapter's length apart, are
suggested as chapter starts.

| Setting | What it does |
|---|---|
| **Shortest pause** | 1 to 6 seconds. Pauses shorter than this don't start a chapter. Raise it when chapters start mid-chapter; lower it when chapters are missed. It starts at a value suited to the book |
| **Shortest chapter** | 1 to 30 minutes (5 at first). No two chapters start closer together than this; of pauses closer than that, the longest is taken |

The list shows each start with a tick, its time, its number and the pause before it. Untick a
start to leave it out. The play button hears the first 20 seconds of that chapter. The heading
above the list says how many chapters there would be. **Use *n* Chapters** replaces the book's
chapters with these; Undo brings the old ones back. If no pause is long enough the sheet says so
and gives the longest pause in the book; a book with music or room sound under the reading may
have no pauses at all.

## Fetch Chapters

**Fetch Chapters…** (in a book's chapter list) looks the book up only in the catalogues that have
chapter lists (AudioSilo, and Audible when it is switched on). On the Mac, it is also in the
Audiobook menu. It is the same window as [Fetch Metadata](metadata.md#fetch-metadata),
for chapters only: you pick one book at a time, there are no ticks, and only the chapters
change.

- The search box starts with the book's title and author. The catalogue menu (**All
  Catalogues**, or "2 of 5 Catalogues") chooses which are asked.
- **Recording** chooses which recording of the book's chapters is shown, when the catalogue
  has several.
- The bars show your chapters (**Yours**) beside the catalogue's, with the lengths and
  chapter counts. A chapter that starts or ends more than 3 seconds from the other list's is
  coloured, and a line marks where the shorter one ends.
- **Compare Chapter Names…** lists the names side by side: see
  [Compare Chapter Names](#compare-chapter-names).
- **Use times from** the catalogue cuts the book into chapters where its list says they start.
  Use it when the recording is the same (the same reader and length). **Use names from** the
  catalogue names the chapters. With only names ticked, its names go on your chapters in order
  and your times stay: use it when the chapters are already right but are called "Track 1",
  "Track 2". A line under the ticks says what will happen and warns when the lengths differ.
- **Use Chapters** applies it and changes nothing else about the book. One Undo takes it back.

## Compare Chapter Names

Opened from **Compare Chapter Names…** in Fetch Chapters. It lists your chapters and the
catalogue's side by side, with columns **Your chapter**, **Starts**, the catalogue's name,
**Starts** and **Apart** (how many seconds apart the two starts are; far-apart ones are
coloured). The mark at the start of each line says:

| Mark | Meaning |
|---|---|
| Green tick | The same name |
| Orange pencil | The names differ |
| Minus | Only in your chapters |
| Plus | Only in the catalogue |

When the times are used, chapters starting within 3 seconds of each other are taken as the same
break. A chapter your list is missing shows **Not in yours**, with **Add**: it puts the chapter
in where it starts, cutting the chapter it falls in. Undo takes it back. On the web page, Review
compares a catalogue's list with the same **Add** button.

## Rename Chapters

Chapters begin as "Track 1", the file's name, the heading heard, or the catalogue's name.
**Rename…** names the selected chapters, or all of them when none is selected, by a pattern.

| Pattern | Gives |
|---|---|
| `Chapter {number}` | Chapter 1, Chapter 2… (the first choice) |
| `Chapter {number}: {name}` | Chapter 1: The Night Shift |
| `{number}. {name}` | 1. The Night Shift |
| `Chapter {number} of {count}` | Chapter 1 of 12 |
| `{number}/{count}` | 1/12 |
| `Part {number}` | Part 1 |
| `{title}, Chapter {number}` | Quiet Engines, Chapter 1 |
| `{title} {number}: {name}` | Quiet Engines 1: The Night Shift |

**Patterns** (Mac) lists these. The four placeholders can be typed or added with a button under
**Placeholders**: **Chapter Number** `{number}`, **Chapter Count** `{count}`, **Chapter Name**
`{name}` (the name it has now) and **Book Title** `{title}`. The **Examples** show the first
three results.

| Option | What it does |
|---|---|
| **Start Chapter numbers at** (Mac) or **First number** (web page) | The number the first chapter gets. Use it for a book whose first chapters are a prologue |
| **Pad numbers to** *n* **digits** (Mac) | 01, 02… with 1 to 6 digits |
| **Write numbers with leading zeros** and **Digits** (web page) | 01, 02… |
| **Reset** (Mac) | Back to the book's last settings |
| **Remove Subtitles** | Keeps only the heading of each name: "Chapter 2: It was a cold morning" becomes "Chapter 2". Off when no name has a subtitle. On the web page it takes off " - subtitle". Use it when Find Chapters took the first words of the text for titles |
| **Rename** | Applies the pattern |

## Chapter pictures

A chapter can have a picture of its own, shown by players while it plays. On the Mac, drag it
onto the chapter's picture in **Chapter Details** (⌘I), or double-click to choose a file; a
right-click offers **Choose Image…**, **Paste** and **Delete**. On the web page, select the
chapter and use **Picture…** (**Change Picture** when it has one), and **Remove Picture**; the
file is a JPEG or PNG.

Pictures are scaled down when they are added, and the colour behind them is chosen, in
[Settings → General](settings.md#general) (**Scale covers and chapter pictures down to**,
**Behind chapter pictures**).
