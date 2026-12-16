# Metadata and covers

Players show and sort books by their details. Type them in [the book panel](library.md#details), or
fetch them from a catalogue.

## Fetch Metadata

1. Choose **Fetch Metadata…** (on the Mac, ⇧⌘F). It searches by the book's title and author.
2. Click the right book. The same book in other catalogues is ticked too when it adds something.
3. Choose what to take for each detail, or leave the suggestion.
4. Click **Fill Missing Only** to fill the empty details, or **Use Chosen Details** to replace them
   all.

One Undo takes it back.

- The menu beside the search field chooses which catalogues are asked.
- To combine more books, tick them too. On the Mac, ⌘-click them. On the web page, Ctrl-click them.
- **Chapters** and **Recording** work as in [Fetch Chapters](chapters.md#fetch-chapters). Your own
  chapters are kept unless you choose others.
- When several catalogues have a detail, the best source for it is suggested. Choose another with
  **Take each detail from** in [Settings → Metadata](settings.md#metadata).

## The catalogues

None of them needs an account. Switch them on and off in [Settings → Metadata](settings.md#metadata).
All are on at first.

| Catalogue | Good for |
|---|---|
| **AudioSilo** | Readers, recordings, genres, chapter lists |
| **Audible** | Readers, series numbers, large covers, chapter lists. Few Finnish books |
| **Apple Books** | Large covers, descriptions, copyright |
| **Open Library** | Printed editions: first year, subjects, covers |
| **Finna** | Finnish libraries: editions on CD, readers, playing time, genres |
| **Suomalainen Kirjakauppa** | Finnish books: descriptions, readers, covers |

**Audible store** chooses which country's Audible is searched. A book sold in only one country is found
only in that store. SonusLibri uses Audible unofficially, so it may stop working.

## Covers

On the Mac, **Choose Cover…** shows the covers the catalogues have, the best first. Double-click one
to use it. **Choose a Picture…** takes a file of your own. The book needs a title first.

On the Mac, you can also drag a picture onto the cover in the book panel, or right-click it to paste
one.

On the web page, click the cover to choose a JPEG or PNG, or drop one on it. The catalogues' covers are
in [Fetch Metadata](#fetch-metadata).

A cover inside added files is used by itself. Large pictures are scaled down as
[Settings → General](settings.md#general) says.

## More Info

On the Mac, **Audiobook → More Info…** has the details fewer players show: the full date, copyright,
ISBN, comments, lyrics and encoder. **Choose Cover…** also searches by the ISBN, which isn't written
into the audiobook.

The web page has no More Info.

## Details from the files

A book added from files takes its empty details from their tags: the title from the album, the author
from the artist, the reader from the composer, and the genre and year. Turn this off with **Fill empty
details from the files' own tags** in [Settings → Metadata](settings.md#metadata).

## Writing details back

Change the details of a made audiobook, and the book panel offers **Update Audiobook Details**. It
writes them into the files in seconds, without encoding again.

A book you added from `.m4b`, `.m4a` or `.mp4` files with AAC audio can have its own files updated:

- **Update Original Files…** writes the details and cover into them. On the Mac, it asks whether to
  write the chapters too. On the web page, it always writes the chapter names, and it can't be undone.
- On the Mac, **Mark as Complete…** does the same and counts the book as made. The old files go to
  the Trash.

The files must still be where you added them from.
