# Chapters

A new book has one chapter per CD track or file, which is rarely where its real chapters are. Find
the real ones by [listening](#find-chapters), [from a catalogue](#fetch-chapters) or
[by hand](#editing-chapters).

## Editing chapters

On the Mac, double-click a book to see its chapters. On the web page, click
**Edit Chapters** to see them.

| Mac | Web page |
|---|---|
| ![A book's chapters on the Mac](images/mac-book.png) | ![A book's chapters on the web page](images/web-book.png) |

| Command | What it does |
|---|---|
| Rename | Type over the name (on the Mac, double-click it). [Rename…](#rename-chapters) names many at once |
| **Join** (on the Mac, ⌘J) | Makes the selected chapters one |
| **Split** (on the Mac, ⇧⌘J) | Makes each file of the chapter a chapter of its own |
| **New Chapter from Files** (web page) | Makes the selected files one chapter |
| **Add Chapter Here** (web page) | Starts a new chapter where the book is playing |
| **Make Selection a New Book** (on the Mac, ⇧⌘B; web page: **New Book from Selection**) | Moves the selection to a book of its own, for a disc that holds parts of two books |
| Move | Drag chapters, or drag files to another chapter |
| **Move up**, **Move down** (web page) | Move the selected chapters (Alt ↑, Alt ↓) |
| **Remove** (on the Mac, ⌘⌫) | Takes the selected chapters or files out |
| **Fetch Chapters…** | [Looks up a catalogue's chapters](#fetch-chapters) |

On a CD set, click a disc to select all its tracks.

On the Mac, **Show Chapter Details** (⌘I) shows the selected chapter's length, files and
[picture](#chapter-pictures).

## Find Chapters

Select one or more books and choose **Find Chapters** (on the Mac, ⇧⌘L). SonusLibri listens in the
background for headings the reader says, such as "Chapter one", "Third chapter" or "Luku 3". The
result waits in [Review](#review-of-found-chapters).

If you stop it, **Find Chapters** goes on where it was. After you choose another speech model, it
listens to the whole book again with the new one.

It knows chapter headings in these languages:

- Spoken as "Chapter three" and "Third chapter": Arabic, Bulgarian, Catalan, Croatian, Czech, Danish,
  Dutch, English, Estonian, Finnish, French, German, Greek, Hebrew, Hungarian, Icelandic,
  Indonesian, Italian, Latvian, Lithuanian, Norwegian, Polish, Portuguese, Romanian, Russian,
  Serbian, Slovak, Slovenian, Spanish, Swedish, Turkish, Ukrainian and Vietnamese.
- Numbered chapters only: Chinese, Hindi, Japanese, Korean and Thai.

On the Mac, it uses Apple's speech recognition or a [Whisper model](#whisper-models), chosen in
[Settings → AI Models](settings.md#ai-models-mac). On the web page, it uses a Whisper model from
[Settings → Tools](settings.md#tools-web-page).

If headings are missed:

- Turn off **Listen only after long pauses** in [Settings → Metadata](settings.md#metadata), to
  hear every file whole. This takes much longer.
- Try a larger Whisper model, most of all outside English.
- If the reader doesn't say the headings, use [a catalogue's list](#fetch-chapters). On the Mac, you
  can also use [pauses](#find-chapters-from-pauses-mac).

### Listening on your Mac (web page)

A server without a graphics card listens slowly. It can have the books listened to on a Mac instead:
see [Sharing with a Mac](../setup-docker.md#sharing-with-a-mac). **Find Chapters** works as before. The
Mac fetches the sound, listens, and sends back the words, while SonusLibri is open on it.

When the Mac is away, the server listens with its own Whisper model or waits for the Mac, as chosen in
[Settings → Access](settings.md#access-web-page). The toolbar says which: "Listening on your Mac",
"Your Mac is away, using Whisper here" or "Waiting for your Mac".

A file the server has begun with Whisper is finished there. To hear it on the Mac, stop it and choose
**Find Chapters** again.

### Whisper models

Larger models hear better and take longer.

| Model | Size | Good for |
|---|---|---|
| **Base** | 148 MB | Small or old computers. Misses more, most of all outside English |
| **Small** | 488 MB | A good start for most languages |
| **Large v3 Turbo (compact)** | 574 MB | Finnish and other smaller languages. Nearly as good as the largest |
| **Medium** | 1.5 GB | Better than Small, about three times as slow |
| **Large v3 Turbo** | 1.6 GB | The best hearing. Needs 4 GB of free memory or a graphics card |

## Review of found chapters

[Review](adding-and-reviewing.md#review) offers the ways to use the chapters that fit the book, the
best first:

| Choice | Use it when |
|---|---|
| The catalogue's names on the chapters found | Both have the same number of chapters |
| The chapters found, as the reader says them | No catalogue list fits |
| The catalogue's names on your own chapters | Your chapters are right but badly named |
| The catalogue's times and names | The catalogue's recording has the same length |
| **Keep the chapters as they are** | Nothing fits |

A warning says when the headings look wrong, for example when a number is missing. Check them before
you use them:

- Untick a wrong heading, or type over its name.
- Untick **Name chapters with the titles the reader says** (on the web page, **Name chapters by the
  titles spoken in them**) if the names contain the first words of the text.

On the Mac, **Check and Change…** opens the list of headings. The **…** menu can analyse the book
again, or [find chapters from pauses](#find-chapters-from-pauses-mac).

On the web page, **Listen Again** analyses the book again, and **Don't Use These** puts the chapters
away.

## Find Chapters from Pauses (Mac)

For a book whose reader doesn't say the headings and that no catalogue lists. **Audiobook → Find
Chapters from Pauses…** suggests chapter starts at the longest pauses.

| Setting | What it does |
|---|---|
| **Shortest pause** | 1 to 6 seconds. Raise it when chapters start in the wrong places; lower it when some are missed |
| **Shortest chapter** | 1 to 30 minutes, 5 at first |

Play a start to check it, and untick the wrong ones. **Use *n* Chapters** replaces the book's
chapters.

A book with music or noise under the reading may have no pauses to find.

## Fetch Chapters

**Fetch Chapters…** in a book's chapter list looks for the book in AudioSilo and Audible, which have
chapter lists.

1. Choose the book, and the **Recording** if there are several.
2. Compare the bars. Chapters more than 3 seconds apart are coloured.
3. Tick what to take:
   - **Use times from** the catalogue cuts the book at its times. Use it only for the same recording:
     the same reader and length.
   - **Use names from** the catalogue names your chapters in order.
4. Click **Use Chapters**. Nothing else about the book changes.

## Compare Chapter Names

**Compare Chapter Names…** in Fetch Chapters lists your chapters beside the catalogue's, and how many
seconds apart they start.

| Mark | Meaning |
|---|---|
| Green tick | The same name |
| Orange pencil | The names differ |
| Minus | Only in your chapters |
| Plus | Only in the catalogue |

**Add** puts in a chapter you lack.

## Rename Chapters

**Rename…** names the selected chapters by a pattern, or all of them when none is selected.

| Placeholder | Is |
|---|---|
| `{number}` | The chapter's number |
| `{count}` | How many chapters there are |
| `{name}` | The name it has now |
| `{title}` | The book's title |

For example, `Chapter {number}: {name}` gives "Chapter 1: The Night Shift".

| Option | What it does |
|---|---|
| **Start Chapter numbers at** (Mac) or **First number** (web page) | The first chapter's number, for a book that starts with a prologue |
| **Pad numbers to** *n* **digits** (Mac) | 01, 02… |
| **Write numbers with leading zeros** (web page) | 01, 02… |
| **Remove Subtitles** | Shortens "Chapter 2: It was a cold morning" to "Chapter 2" |

## Chapter pictures

Some players show a chapter's own picture while it plays.

On the Mac, drag a picture onto the one in **Chapter Details** (⌘I), or double-click it to choose a
file. On the web page, select the chapter and choose **Picture…**, for a JPEG or PNG.

[Settings → General](settings.md#general) sets how large pictures can be, and the colour behind them.
