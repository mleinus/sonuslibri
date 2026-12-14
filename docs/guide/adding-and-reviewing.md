# Adding books, Review and Check Library

## Add Files

Audio files become books in the library. You can add audio files, folders of them, and
playlists (`.m3u`, `.m3u8`, `.pls`). The files are copied into the library, so the originals are
never changed while adding. (Settings → General can later clear or trash them after an audiobook is
made; see [Settings](settings.md#general).)

On the Mac there are four ways in:

- **Add Files** in the toolbar, or **Audiobook → Add Files…** (⌘O). An open panel asks for the
  files, folders or playlists.
- Drop them on the window.
- **Audiobook → Add Music Selection** (⌥⌘M), or **Add Music** in the toolbar: the tracks selected in
  the Music app. It is there while the Music Selection add-on is on.
- **File → New Book** (⌘N) makes an empty book to add files to. It is not listed in the library
  until it has audio or a title.

On the Mac, with a book open, what you add goes into that book as new chapters. Dropping audio on the cover in
the book panel adds it to that book too. Otherwise each book found becomes a book of its own (an
empty book that is selected is filled first). While SonusLibri is ripping or making a book, what
you add waits its turn; the status display says "2 more to add after this". While files are
looked at it says "Looking for audio files… 42 found", and **✕** stops it. A choice with no audio
in it says "No audio files in…".

On the web page:

- **Add Files** in the toolbar opens a window, also called **Add Files**. Under **From this
  computer**, **Choose Files…** and **Choose a Folder…** pick files in your browser. They are
  uploaded to the server.
- Under **On the server** you can pick audio that is already on the server, in the folders it
  was set up to add from (in Docker, `/input`). With more than one folder a menu chooses between
  them. Open folders with their names, tick the folders or files, and choose **Add 3 Selected**.
  The back arrow goes up one folder.
- When exactly one book is selected, a switch **Add to “The Lantern Road” instead of making new
  books** puts what you add into that book.
- Drop files or folders anywhere on the page. The page says "Drop to add to the library".
- **New Book** in the library's bar makes an empty book to add files to.

On the web page, an upload shows "Sending 3 of 12" with a bar and **Stop**. Files that are not audio and files that
are too large to send from a browser are left out, and a line says how many. **Stop**, or a failed
upload, adds nothing.

### How files become books

- A folder of files becomes one book, its files in the order of their names (Disc 1 before Disc 2,
  track 2 before track 10). Folders named like discs (`CD 1`, `Disc 2`) next to each other are
  joined into one book. Files with the same album tag go together. A playlist is a book of its
  own. Identical copies of a file are counted once. On the Mac, these include the copies Finder
  makes beside a file.
- Each file is a chapter at first. A file with chapter marks of its own (an M4B) is split at them
  when **Split added files at their own chapter marks** is on (Settings → General).
- Chapters are named by the files' title tags or by the file names, as **Name added files by**
  says (**Their File Names** or **Their Title Tags**; Settings → General).
- With **Fill empty details from the files' own tags** on (Settings → Metadata), album becomes the
  title, artist the author, composer the reader, and genre and year come along. Nothing you typed
  is replaced.
- CD rips you made earlier are recognised by their cue sheets and logs: a disc ripped as one file is
  cut at its tracks, the rip's checks are kept, and the book is a CD set. See
  [Earlier rips](cds.md#earlier-rips).

## Adding made audiobooks (Mac)

Audiobooks you made earlier can be listed in the library so you see them with the rest. Choose
**Audiobook → Add Made Audiobooks…** and pick the audiobook files, or a folder that holds them.
From a folder only `.m4b` files are taken; a file you pick yourself can be any audio.

Each file is read where it is, cut at its own chapter marks, with the details and cover it carries.
Nothing is copied into the library, so the file stays where it is. The books are listed under
**Audiobooks** and count as made. SonusLibri does not offer to make them again, because their audio
is the audiobook. Files that are already in the library are left out, and the status display says
how many ("2 audiobooks already in the library"). Made audiobooks can only be added while nothing
else runs.

The web page has no command for this.

## How added books are prepared

With **Prepare added books automatically** on (Settings → Metadata, on by default), a book added
from files is analysed in the background. A CD set is prepared the same way as its discs are
ripped.

1. **Its language.** A book needs a language for the speech recognition. It is told from the book's
   sound. When the sound fits no language the recognition knows, SonusLibri asks once which
   language the books of that add are read in. A book read in another language is put right in its
   **Language** menu in the book panel.
2. **Its opening.** The first minute of the book is heard. Most audiobooks start with their title,
   author and reader ("Quiet Engines by Tomas Reyes, read by Mia Lund"). That, or the files' tags,
   is looked up in the catalogues. Every book added together has its opening heard first, so they
   are recognised early. With **Detect the title, author and reader from the start of a book** off
   (Settings → Metadata), no opening is heard and the book is looked up by its title and author as
   its tags gave them.
3. **Its chapters.** Then the whole book is analysed for spoken chapter headings ("Chapter one",
   "Luku 1", "Kolmas osa"). With **Listen only after long pauses** on, only the start of each file
   and the moments after pauses of 2 seconds or more are heard, which takes a fraction of the time.
4. **The catalogue's chapter list**, when the matched book has one (AudioSilo, Audible), is fetched
   to compare.

While it runs, the status display says "Preparing “Quiet Engines”: details and chapters · Review
shows it when it is ready", and then which book is being analysed, the file, and how many headings
were found so far. In the library a book being prepared says **Analysing** or **Waiting to be
analysed**.

**Nothing is filled in by this.** What was found waits for you in [Review](#review), and the book
is listed under **To Review**. When the last of the books settles, the status display says how
many are ready. On the Mac, a notification says so too when SonusLibri is not in front (switch it
under Settings → Notifications → **Added books are prepared**). A prepared book with nothing found
and nothing missing doesn't ask for a review.

Preparing needs a speech recogniser. On the Mac one is built in, or a Whisper model chosen in
Settings → AI Models. On the web page a recogniser has to be switched on in Settings; the
**Find Chapters** button's tooltip says when none is. With **Prepare added books automatically**
off, nothing runs until you choose **Find Chapters**.

## Review

![Review on the Mac](images/mac-review.png)

**Review** goes through the prepared books and shows what was found for each, so you decide what
the book gets. Review has no effect on a book until you use it.

On the Mac, open it from the toolbar (the **Find Chapters** button reads "3 to Review", pulses
and opens Review while books wait), from **Audiobook → Review…**, from the **Review…** button on
a book's row or card, or from its checklist.

On the Mac, Review is a window over the library that goes through the waiting books one at a time
("book 2 of 3"). From the top:

| Part | What it does |
|---|---|
| **Title** and **Author** | Type over them. What is in the fields is what the book gets; an empty field takes the match's. The author field's **Search Again** looks the catalogues up with what you typed. It becomes the Return key while the fields differ from the last search |
| **Match** | The book the catalogues gave, with its source, series and year, or "No match in the catalogues". **Other Matches…** opens Fetch Metadata for the book, and you come back to its review. If the catalogues can't be reached, it says so and keeps the match shown |
| **Use This Spelling** | Shown when a catalogue writes the title or author differently from the fields: puts its spelling in them |
| **Detected in the audio** | What was heard at the start of the book |
| **Will also fill in** | The other details the match brings (**Read by**, **Series and number**, **Genres**, **Year**, **Language**, **Description**, the **Cover**, and how many discs a CD set has). Only what the book has nothing for is filled in. Without a match, the reader and edition heard at the start |
| The cover and **Other Covers…** | The book's cover, or the match's, which **Use** fills in. **Other Covers…** opens Choose Cover for the book, and you come back |
| **Chapters** | The book's chapters beside the catalogue's recording ("2 h 48 min · 4 chapters · same length", or the difference in orange). Which the book gets is chosen in **Use:** below |

On the Mac, the **Use:** menu says what happens to the chapters. It offers what applies to this
book:

- the catalogue's names on the chapters found by analysing;
- the chapters found by analysing, as the reader says them;
- the catalogue's names on the book's own chapters;
- the catalogue's chapter times and names;
- keep the chapters as they are.

On the Mac, the best that applies is chosen. When the headings found look wrong (a number passed over, a count
starting at two), the warning shows with the list open, and the menu starts at keeping the chapters,
so pressing Return never cuts a book at them. A line also says when some files couldn't be
analysed.

On the Mac, beside the menu:

| Control | What it does |
|---|---|
| **Check and Change…** | Shows every heading found: a tick to use it, where its chapter starts, its name to type over, and what the reader said there. **Undo Changes** uses every heading again with the names as heard. **Show Fewer** folds it. When the spoken titles are more than numbers, a switch chooses whether chapters are named with them (“Chapter 1: The Gate”) or just by their number |
| The **…** menu | **Analyse the Rest** (when some files weren't analysed), **Analyse Again**, **Find Chapters from Pauses…** (see [Finding chapters from pauses](chapters.md#find-chapters-from-pauses-mac)) and **Don't Use These Chapters** |

On the Mac, the buttons at the foot:

| Button | What it does |
|---|---|
| **Use and Next** (Return) | Gives the book what is shown and moves to the next. On the last book it reads **Use**. One Undo takes a book's review back |
| **Not This Book** | Puts the match away, because the book was recognised as the wrong one. The title and author stay as typed, to search again or to use without a match |
| **Skip** | Leaves the book waiting in To Review and goes on to the next |
| **Close** (Escape) | Shown when no book is waiting. Escape also closes Review while books wait, and ends the walk |

On the Mac, after the last book, the status display says how many books were filled in, and that Undo takes
the last one back.

On the web page, Review is a page of its own for one book, and you reach it with **Review…** from
the chapters panel, the checklist, the book panel's next step, or the **To Review** list. The back
arrow returns to the library, and **Show the Chapters** goes to the book's page. From the top:

| Part | What it does |
|---|---|
| **Listening for chapters…** | Shown while the book is still being analysed, with **Stop Listening** |
| **Worth a look** | Why the headings found may not be the chapters (a number passed over) |
| **The book** | The match (title, author, reader, year, source) with **Not This Book**, what was heard at the start, and a **Title** and **Author** form with **Search the Catalogues**. What you type here becomes the book's own when you use the chapters |
| **The chapters** | How many chapter beginnings were heard, and the catalogue's chapter list with whether it is the same length. One button for each thing that can be done with them, the best first and highlighted; choosing one uses it and opens the book's page. **Listen Again** analyses the book once more. **Don't Use These** puts the chapters found and the list away |
| A table of headings | A tick **Use**, a play button, where each chapter **Begins**, what was **Heard**, and a **Name** to type over. A switch **Name chapters by the titles spoken in them** appears when the titles are more than numbers |
| A comparison table | The book's chapters beside the catalogue's, with the difference in seconds. **Add** begins a chapter in the book where the catalogue has one and the book doesn't |

The web page has no **Skip**, **Use and Next**, **Other Matches…**, **Other Covers…**, **Use This
Spelling** or **Find Chapters from Pauses…**. To go on to the next book, open it from the **To
Review** list.

## Check Library

**Check Library** reads every book's folder and the library's working folder and lists what needs
looking at. Nothing is changed until you choose a fix. On the Mac, open it with **File → Check Library…**, greyed
while a disc rips or a book is made. On the web page, open it with **Check Library** at the foot
of the sidebar. A bar shows how far the reading is. When nothing is wrong, it says **Nothing to Fix**.

Findings are listed by kind, each with a count and a line that says what it means.

| Kind | What it is | Fixes on the Mac | Fixes on the web page |
|---|---|---|---|
| **Missing Files** | Audio or pictures a book lists that are no longer in its folder | **Locate…** asks for a folder holding the files and copies those with the same names back into the book. **Remove from Book** takes the missing files out of the book (Undo puts them back) | **Find the Files…** asks which server folder to look in (and an optional folder in it), then puts back what it finds. **Remove from the Book** asks first, and can be undone |
| **Half-Ripped Discs** | Discs whose ripping stopped part way. Inserting the disc goes on from where it stopped | **Throw Away…** deletes the tracks ripped so far, after asking; the disc can then be imported again from the start | **Show the Import** opens the CD import |
| **Discs Still to Import** | CD sets with discs not imported yet | **Show Book** | none |
| **Duplicates** | Books with the same title and author, or one CD imported twice | **Show in Library** selects the books, to compare them or remove one | none |
| **Out of Date** | Books changed since their audiobook was made, or whose audiobook files were moved | **Update Details** when only the details changed and the files can be updated in place, else **Create Again**. **Create All Again** does all of them | **Update Details** or **Create Again** |
| **Large Pictures** | Covers and chapter pictures larger than **Scale covers and chapter pictures down to** allows (Settings → General). Only new pictures are scaled down on their own | **Shrink**, or **Shrink All**, scales them down, keeping their shape | **Make Smaller** |
| **Files No Book Uses** | Files in book folders and the working folder that no book uses | **Show in Finder**, or **Move to Trash…**, which can be taken back out of the Trash until it is emptied | **Delete…** asks first, and cannot be brought back from there |

On the web page, a finding about one book also has **Show the Book**. **Check Again** reads the
library again. The back arrow returns to the library.

On the Mac, **Done** closes the window (Escape does the same); the library is read again after
each fix.
