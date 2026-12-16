# Adding books, Review and Check Library

## Add Files

Add audio files, folders, or playlists (`.m3u`, `.m3u8`, `.pls`). SonusLibri copies them into the
library and leaves the originals alone.

On the Mac, add files like this:

- Click **Add Files** in the toolbar (⌘O), or drop files on the window.
- With a book open, the files go into that book. Files dropped on a book's cover do too.
- **Audiobook → Add Music Selection** (⌥⌘M) adds the tracks selected in the Music app.
- **File → New Book** (⌘N) makes an empty book to add files to.

On the web page, add files like this:

- Click **Add Files** in the toolbar, or drop files anywhere on the page.
- **From this computer** uploads files from your browser. **On the server** lists the folders the
  server may add from (`/input` in Docker).
- With one book selected, you can add the files to that book instead of making new ones.
- If you stop an upload, or it fails, nothing is added.

Files added while a disc is ripped or a book is made wait their turn.

### How files become books

- A folder becomes one book, its files in the order of their names. Files with the same album tag
  go together.
- Folders named like discs (`CD 1`, `Disc 2`) beside each other become one book.
- A playlist becomes one book.
- Identical copies of a file are added once.
- Each file is one chapter. A file with chapter marks, such as an M4B, is split at them.
- A CD rip with a cue sheet or log becomes a CD set: see [Earlier rips](cds.md#earlier-rips).

[Settings → General](settings.md#general) has the options for chapter marks and names.
[Settings → Metadata](settings.md#metadata) chooses whether the files' tags fill in the details.

## Adding made audiobooks (Mac)

**Audiobook → Add Made Audiobooks…** lists audiobooks you made earlier in the library. Choose the
files, or a folder of `.m4b` files.

The files stay where they are. The books appear under **Audiobooks** and count as made. You can
add them only while nothing else runs.

## How added books are prepared

A book added from files is analysed in the background:

1. **Language.** SonusLibri tells it from the sound, and asks if it can't.
2. **Opening.** It listens to the first minute for the title, author and reader, and looks the book
   up in the catalogues.
3. **Chapters.** It listens for spoken headings such as "Chapter one" or "Luku 1".
4. **Chapter list.** It fetches the catalogue's list, if there is one, to compare.

Nothing is filled in yet. The book waits under **To Review** until you go through it in
[Review](#review). A book with nothing found and nothing missing isn't listed there.

On the Mac, this works with the built-in speech recognition. On the web page, download a speech
model first in [Settings → Tools](settings.md#tools-web-page).

To analyse books only when you choose **Find Chapters**, turn off **Prepare added books
automatically** in [Settings → Metadata](settings.md#metadata).

## Review

![Review on the Mac](images/mac-review.png)

Review shows what was found for a book. The book changes only when you accept it.

On the Mac, click **3 to Review** in the toolbar, or **Review…** on a book. The waiting books come
one after another:

| Part | What it does |
|---|---|
| **Title** and **Author** | What the book gets. Type over them, and **Search Again** looks them up |
| **Match** | The book found in the catalogues. **Other Matches…** lets you pick another |
| **Use This Spelling** | Takes the catalogue's spelling of the title and author |
| **Will also fill in** | Details the match adds. Only empty ones are filled |
| **Other Covers…** | Opens [Choose Cover](metadata.md#covers) |
| **Use** | What happens to the chapters: see [Review of found chapters](chapters.md#review-of-found-chapters) |

On the Mac, the buttons at the bottom are:

| Button | What it does |
|---|---|
| **Use and Next** (Return) | Fills in what is shown and goes to the next book |
| **Not This Book** | Drops a wrong match and keeps the title and author you typed |
| **Skip** | Leaves the book in To Review and goes on |
| **Close** (Escape) | Ends the review |

On the web page, choose **Review…** on a book. Each book has its own page:

| Part | What it does |
|---|---|
| **Worth a look** | Why the headings found may be wrong, such as a number passed over |
| **The book** | The match, and what was heard at the start. **Not This Book** drops a wrong match, and **Search the Catalogues** looks again |
| **The chapters** | A button for each way to use the chapters, the best first. Choosing one accepts the review |
| The table of headings | Untick, rename or play each heading |
| The comparison table | Your chapters beside the catalogue's. **Add** puts in a chapter you lack |

On the web page, open the next book from the **To Review** list.

One Undo takes a review back.

## Check Library

Check Library looks for problems in the library's folders. It changes nothing until you choose a
fix. On the Mac, open it with **File → Check Library…**. On the web page, it is at the bottom of
the sidebar.

| Kind | What it is | Fixes on the Mac | Fixes on the web page |
|---|---|---|---|
| **Missing Files** | Audio or pictures no longer in the book's folder | **Locate…** copies them back from a folder you choose. **Remove from Book** goes on without them | **Find the Files…** looks in a server folder. **Remove from the Book** goes on without them |
| **Half-Ripped Discs** | Discs whose ripping stopped. Insert the disc to go on | **Throw Away…** deletes what was ripped | **Show the Import** |
| **Discs Still to Import** | CD sets that lack discs | **Show Book** | none |
| **Duplicates** | Books with the same title and author, or one CD imported twice | **Show in Library** | none |
| **Out of Date** | Books changed since their audiobook was made, or whose audiobook was moved | **Update Details**, or **Create Again** | **Update Details**, or **Create Again** |
| **Large Pictures** | Pictures larger than [Settings → General](settings.md#general) allows | **Shrink** | **Make Smaller** |
| **Files No Book Uses** | Leftover files | **Move to Trash…** | **Delete…**, which can't be undone |
