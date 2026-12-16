# Troubleshooting

When something goes wrong, SonusLibri says so in words: in an alert, in the status line, in a
red or yellow note beside a setting, or in the notes a rip leaves. This page lists those
words, why they appear and what to do. It is grouped by where the trouble shows. Quoted text
is what the program says; a name or number in it changes from case to case.

On the web page and in Docker, most problems are about folders, the CD drive and signing in;
those are at the end, under [The web page and Docker](#the-web-page-and-docker).

## CDs and drives

### No disc, or the drive isn't ready

You see: "There is no disc in the drive.", "The drive is getting ready. Try again in a
moment.", "The drive isn't ready.", "The disc was changed.", or "The drive didn't answer."

The drive reports this itself. A disc that was just inserted needs a few seconds to spin up.
Wait a moment and try again. If "The disc was changed." appears while ripping, the disc was
taken out or swapped: put it back and import it again.

### The disc can't be read

You see: "The disc couldn't be read at this place (the drive reports a read error).", "The
drive reports a fault of its own.", "This isn't an audio track.", or "Sectors … can't be
read".

The disc is dirty, scratched or worn, or the track isn't audio (a data disc, or a CD with a
data track). Clean the disc and import it again. For a worn disc use
[careful reading](cds.md#careful-reading). If the drive keeps reporting a fault, try another
drive.

### The disc can't be imported, or may have read errors

You see an alert titled "The disc couldn't be imported", "Some tracks of disc 2 couldn't be
imported", "Disc 2 wasn't read completely" or "Disc 2 may have read errors". Under it are the
tracks in doubt, and what was found of each: tracks that couldn't be read, a track shorter
than on the disc, or tracks that don't match other people's rips (AccurateRip, CUETools). See
[What the checks tell you](cds.md#what-the-checks-tell-you).

The tracks that were read are kept. Clean the disc and import it again; a disc read without
the [careful reader](cds.md#careful-reading) can be read with it. If two drives rip at once,
the alert shows both reports together under "Some discs may not have been read completely".

### The drive won't let go of the disc

You see: "The drive is holding the disc: its tray is locked.", "The disc couldn't be
ejected", "Disc 5 is imported, but the disc couldn't be ejected:", or "It couldn't be ejected:"
after a message about a disc that was skipped.

Something else is using the disc, or the drive refused. Close other programs that read the
disc, then eject again.

### The disc stays in the drive after its import

You see: "Disc 5 is imported. Take it out and insert another disc of “*the book*”."

**Eject each CD when it's imported** is off in **Settings → CDs**. Turn it on and each disc is
ejected when it is done. For a disc in a server's drive, that is the server's own setting, on
its page.

### Which disc is this?

You see, in the Import CD window:

- "Which disc of *the book* is this? Its disc information doesn't say: set its number and
  Import." Set the disc's number (CD 1, CD 2…) in the window, then import.
- "This disc seems to be from “*another book*”, not *this book*. If that's wrong, choose Don't
  Use Disc Information and Import." The disc's own information names a different book than the
  one you chose to add it to. If the information is wrong, choose **Don't Use Disc
  Information**; if you chose the wrong book, choose the right one.
- "Disc 2 is already in *the book*." Importing it again replaces its tracks, and the program
  asks before it does.
- "This disc is already in “*the book*” as disc 2": the same disc, found by its table of
  contents, is in another book already.
- "The same disc is being ripped in the other drive", or "Disc 2 of *the book* is being ripped
  in the other drive". Wait until that rip ends.

Nothing is imported while files are being added or an audiobook is being made: the disc waits
and is imported when that work ends.

See [Importing a disc](cds.md#import-cd).

### The drive watcher ejected my disc (Mac)

You see, in the watcher's menu, a message ending "ejected." such as "Disc 2 is already in
*the book*: ejected."

The [drive watcher](cds.md#the-drive-watcher-mac) has no window to ask in, so it leaves a
disc it can't decide about, says why and ejects it. Insert the disc again with the app's
window open and choose in the Import CD window.

### The library is open in another copy

You see: "This library is open in another copy of SonusLibri", saying "It is open on
*computer name*. This window only shows it: changes made here aren't saved, and discs can't
be imported into it. Quit one copy to work in the other." Importing then says "Discs can't be
imported here".

Only one copy at a time may change a library; the library is marked as in use by the copy
that has it. Quit the other copy. If the other copy crashed or lost power, the mark runs out
by itself after up to ten minutes. In Docker, give the container the same hostname each time
(see [Updating](#updating)).

### The drive shows "not in AccurateRip's list"

Settings → CDs lists each drive with its read offset and a note:

| Note | Meaning and what to do |
|---|---|
| "looking it up on accuraterip.com…" | The lookup is running. |
| "found on accuraterip.com" | Done: the offset is stored. |
| "not in AccurateRip's list: worked out from the first disc AccurateRip knows" | The drive isn't in the list. The offset is worked out from the first disc AccurateRip knows. Or enter the offset by hand. |
| "accuraterip.com couldn't be reached: asked again at the next start" | No internet, or the site was down. It is asked again the next time the program starts, or use **Look Up Again** (Mac) or **Look Up Read Offsets** (web page). |
| "looking offsets up is off" | Looking offsets up is switched off in the CD settings. Switch it on, or set the offset by hand. |

Without a read offset, AccurateRip can't check a rip: see
[The checks say they couldn't check](#the-checks-say-they-couldnt-check). Settings are in
[CDs](settings.md#cds).

## Ripping and rip checks

### The checks say they couldn't check

The notes after a rip say what each check found. These notes are about the checks, not about
the audio:

| You see | Why, and what to do |
|---|---|
| "AccurateRip doesn't know this disc yet." / "The disc isn't in the CUETools database" | Nobody has put this pressing in the database. Nothing is wrong with your rip; it just can't be compared. |
| "AccurateRip couldn't be reached: …" / "The CUETools database couldn't be reached: …" | No internet, or the service answered with an error. Import again later if you want the check. |
| "AccurateRip knows this disc, but the drive's read offset is unknown, so it couldn't be checked" | Set the drive's read offset in Settings → CDs, then check again. |
| "AccurateRip: none of the 18 tracks match (perhaps another pressing of the disc)" / "CTDB: no track matches (perhaps another pressing of the disc)" | Your disc is a different pressing than the ones in the database. It isn't a sign of a bad rip by itself. |
| "AccurateRip: no track could be checked" | None of the tracks had data to compare with. |
| "AccurateRip: the tracks as read couldn't be opened" | The read tracks in the working folder could not be opened. Import the disc again. |
| "CTDB: the repaired tracks couldn't all be put in (…), so those stay as read" | A repair was found but could not be written. The tracks stay as they were read. |

### A track doesn't match

You see: "Track 7 doesn't match AccurateRip, where other rips of this disc agree on it: it may
have read errors. Clean the disc and import it again, or read it with the careful reader." A
similar line names the CUETools database.

Other people's rips agree with each other but not with yours on that track. Clean the disc and
import it again, or use [careful reading](cds.md#careful-reading). A rip that can be repaired
from the CUETools database is repaired by itself; the note says "CTDB: repaired …". On the
Mac, a doubted track is read again with the careful reader before the disc comes out, unless
that is switched off in the Careful CD Reader's settings.

When the line ends "it may have read errors, though it was read carefully. Clean the disc and
import it again.", the careful reader read the track and it still differs: the disc is likely
dirty or damaged there. Clean it and import it again.

### A track is shorter than the disc says

You see: "Track 4 is … shorter than on the disc: part of it may not have been read. Clean the
disc and import it again."

The drive gave up on a part of the track. Clean the disc and import it again.

### A rip stopped part way

If the program quits, the disc is taken out or the power goes in the middle of a rip, the
disc is kept as a half-ripped disc. Put the disc back in and the rip goes on from where it
stopped. **Check Library** lists these under **Half-Ripped Discs**; see
[Check Library](#check-library).

### Earlier rips

You see: "“*name*” isn't 44.1 kHz 16-bit stereo audio as read from a CD.", or "*name* couldn't
be checked".

Only exact CD audio can be checked against the databases. A folder ripped as something else
is added without the check. See [Earlier rips](cds.md#earlier-rips). If the rip log says a
track didn't match, you see "The *EAC* log says track 3 doesn't match AccurateRip: it may
have read errors."

## Adding files

You see:

| Message | Why, and what to do |
|---|---|
| "“*name*” doesn't contain audio that can be read." | The file has no audio, or isn't an audio file. |
| "“*name*” is protected (for example an Audible .aa/.aax file) and can't be added." | Protected files can't be read. Use an unprotected copy. |
| "“*name*” can't be read: …" | The file is damaged or an unusual format. The reason follows. |
| "Some files couldn't be added" | The list under it names each file and why. The others were added. |
| "*Source* can't be added." / "*Source*: nothing to add" (Mac) | An add-from source (such as the Music app on the Mac) brought nothing. For the Music app: "Select some downloaded tracks in Music, then try again." |
| "Music isn't open. Open Music, select some tracks, and try again." / "Music isn't available." / "Music isn't responding." (Mac) | On the Mac, the Music app must be running for that source to work. |
| "Made audiobooks can be added once this is done" (Mac) | Wait for the running work to end, then add the audiobooks. |
| "No audiobooks found in what was chosen" / "… already in the library" (Mac) | **Add Made Audiobooks…** takes only `.m4b` files not yet in the library. |
| "No audio files in “*name*”" | The file or folder chosen has no audio. |

On the web page, files are sent from the browser to the server, or read from the server's
**Audio to add** folder:

- "“*name*” isn't an audio file SonusLibri reads, so it wasn't taken." The type isn't one the
  program reads.
- "“*name*” isn't in the source folder." The file is no longer in the folder the server reads.
  Check the folder is passed in to the container (see
  [Folders and permissions](#folders-and-permissions)).
- "The library's folder can't be written to." The server can't write into the library: see
  [Folders and permissions](#folders-and-permissions).
- "The server can't be reached." appears while sending files if the connection to the server
  breaks: see [The page doesn't load, or stops answering](#the-page-doesnt-load-or-stops-answering).

See [Adding audio files](adding-and-reviewing.md#add-files).

### The library's folders couldn't be made

You see: "The library's working folder (.sonuslibri) couldn't be created.", "The library's
folder for added audio couldn't be created.", or "The library's folder for pictures couldn't
be created."

The library folder can't be written to. Check it exists, that you may write to it, and that
the disk isn't full. On the web page this is the **Library** folder: see
[Folders and permissions](#folders-and-permissions).

### Some books couldn't be saved

You see: "Some books couldn't be saved in the library", followed by the reasons. Free space on
the disk the library is on, or check that the folder can be written to, then make a change in
the book to save it again.

### Added files couldn't be moved to the Trash (Mac)

You see: "Some added files couldn't be moved to the Trash". The files that couldn't be moved
are listed; they were left where they were. The program only moves to the Trash what you asked
it to under **What it was made from** (see
[Where audiobooks are made](making-audiobooks.md#where-audiobooks-are-made)). Remove them
yourself if you want them gone.

## Chapters

### No chapters were found by listening

You see:

- "No speech recogniser is switched on." Switch a speech recogniser on.
- On the web page, "No speech recogniser is switched on, so chapters can't be found by
  listening. Settings → Plugins has them; a speech model is needed too." Switch a speech
  recogniser on and download a speech model in **Settings → Tools**. See
  [Tools](settings.md#tools-web-page).
- On the web page, the **Find Chapters** button is greyed out with "Chapters can't be found by
  listening on this server." Same cause.
- "*Book*: no chapter headings heard while ripping (the reader may not say them)". Some
  readers don't say a heading before each chapter. Use
  [a catalogue](chapters.md#fetch-chapters) instead. On the Mac, you can also use
  [pauses](chapters.md#find-chapters-from-pauses-mac).
- "*Book*: 3 tracks couldn't be analysed (*reason*)". The tracks named could not be heard;
  the others were.
- "*Book* wasn't analysed: no language chosen". When the program can't tell the language, it
  asks which language the book is read in (**Don't Analyse** is one choice). Choose a
  language when the program asks.
- "It doesn't sound like *Finnish*, the language speech recognition is ready for." The program
  heard a different language than the ones it has a model for. Choose the right language, or
  download a model for it.

See [Finding chapters by listening](chapters.md#find-chapters).

### Chapters are in the wrong place

Chapters found by listening or from pauses are suggestions. When the numbers heard skip some,
Review notes "Numbers 4, 7 weren't heard: those chapters are inside the one before" (the
numbers vary). Check them in [Review](adding-and-reviewing.md#review) and fix them by
hand: see [Editing chapters](chapters.md#editing-chapters). On the web page, if a chapter can't
start where you drop it, it says "A chapter can't begin there."; choose another place.

### The chapter list from a catalogue didn't load

You see: "No catalogue that is switched on has chapter lists. Turn AudioSilo or Audible on in
Settings → Metadata." (also "…has chapter names and times"), "That isn't one of the books
found for this book. Search again.", or "The chapter list couldn't be loaded: …".

Switch a catalogue with chapter lists on in [Settings → Metadata](settings.md#metadata), search
again, and choose a book. If the reason is a network error, try again later.

## Fetch Metadata and covers

You see:

| Message | Why, and what to do |
|---|---|
| "No Catalogue Chosen" | Every catalogue is off in the window. Switch some on in the window, or in [Settings → Metadata](settings.md#metadata). |
| "No Books Found" / "No match in the catalogues" / "No catalogue has a book by that title." | The catalogues have nothing under that title and author. Change the title or author in the search and search again. |
| "Couldn't reach the catalogues" / "The catalogues couldn't be reached. Try again in a while." | No internet, or a catalogue is down. Try again later. In a batch, the notes say which catalogue: "*Name* couldn't be reached: …". |
| "No Covers Found" / "No Cover Plugins Are On" | Switch a cover source on in Settings → Metadata. See [Covers](metadata.md#covers). |
| "the cover couldn't be downloaded: …" / "*Source*'s picture couldn't be downloaded: …" | The catalogue named a picture that couldn't be fetched. Choose another cover, or add one by hand. |
| "*Source*'s picture isn't on the web." / "*Source*'s picture isn't one that can be read." | The catalogue has no picture, or it isn't an image. |
| "That isn't a picture that can be read. JPEG and PNG pictures work." | Convert the picture to JPEG or PNG. |
| "More details from *source* couldn't be loaded: …" | Try again. |
| "*Service*'s answer wasn't in the expected form." | The service changed or is having trouble. Try again later. |
| "Nothing was changed: the book had everything chosen already." | Not an error: every field you chose was already filled. |

How the network errors read: "it didn't answer in time", "its address wasn't found", "this
computer isn't connected to the internet". Check the computer's connection first.

See [Fetch Metadata](metadata.md#fetch-metadata).

### Writing details back into the files

You see: "“*name*” isn't an MPEG-4 audio file (.m4b or .m4a): only those can have their details
written in.", "“*name*” doesn't hold AAC audio, so its audio can't be copied as it is.", "The
files this book was added from can't be updated.", "The files this book was added from aren't
in a source folder, so they are left as they are.", or "The original files of “*book*”
couldn't be updated".

Only `.m4b` and `.m4a` files that hold AAC can have their details written in without
encoding again. On the web page the original files must be in the source folder the server
reads. See [Writing details back](metadata.md#writing-details-back).

## Making audiobooks and the queue

You see:

| Message | Why, and what to do |
|---|---|
| "Nothing to create" | "The selected books have no audio yet: add files or import a CD into them first." |
| "Not enough space" | "“*disk*” needs 2.1 GB and has 1.4 GB free." Each part is briefly written twice as it is finished, so the largest part is counted once more. Free space on that disk, or change the output folder in [Settings → Output](settings.md#output). Nothing was started. |
| "The folder for “*book*” can't be created" | The output folder can't be written to, or the disk is read-only. Check the folder in Settings → Output. Nothing was started. On the web page, the `/audiobooks` folder must be passed in and writable. |
| "“*book*” couldn't be created" | The reason follows. Common ones are below. |
| "“*book*” couldn't be updated" | Same, when an audiobook is brought up to date. |
| "Creating the audiobook was stopped." | You stopped it. Nothing is wrong. |

Reasons that follow "couldn't be created":

- "The audio couldn't be read: …" or "The file "*name*" appears to be damaged and can't be
  read". One of the book's files is damaged. Re-import the disc, or replace the file.
- "The audiobook couldn't be written: …" The disk is full or the folder can't be written to.
- "These audio settings (…) aren't supported by the encoder." Choose another quality in
  [Quality](making-audiobooks.md#quality).
- In Docker, "HE-AAC can't be made here (this FFmpeg has no libfdk_aac), so it is made as AAC at a
  higher bit rate, which sounds the same and takes twice the room." This is a notice, not an error. The
  Docker image's FFmpeg can't make HE-AAC.
- On the web page, "*tool* wasn't found. Install it (on Debian or Ubuntu: apt install …), or say where it is in
  Settings." FFmpeg or whisper.cpp is missing. In the Docker image they come inside; if you
  use your own, see [Tools](settings.md#tools-web-page).
- On the Mac, "“*name*” can't be moved to the Trash (…), so it was left as it was." The file
  stays; remove it yourself, or create the audiobook again.

If something is queued, it starts when the earlier work ends. **Queue** shows "Paused: nothing
waiting starts" while the queue is held: press **Run**. See
[The queue](making-audiobooks.md#queue).

### An audiobook was made but is gone from where it was

**Check Library** lists the book under **Out of Date** with "Its audiobook files were moved or
removed". On the web page, playing the audiobook gives "The audiobook hasn't been made, or
isn't where it was made any more." Create it again. See [Check Library](#check-library).

### Playing a file (web page)

You see: "This file can't be played here.", "The file isn't where the library keeps it.",
"FFmpeg is needed to play this file here, and it wasn't found.", "FFmpeg couldn't convert the
file: …", or "There is no sound from there on."

The server uses FFmpeg to convert a file for playing here. If FFmpeg is missing, see [Tools](settings.md#tools-web-page). If the file is missing,
see [Check Library](#check-library).

## Sending to a home server

Sending is described in [Sending to a server](making-audiobooks.md#send-to-server). You
see an alert "*Server* didn't get “*book*”", or after several books "*Server* didn't get 3
audiobooks", with the reason for each book. A book that didn't arrive stays in the library, even
if you chose to remove sent books.

| Reason | What to do |
|---|---|
| "*Server* isn't set up yet: Settings still needs *…*." | Fill in what is named in [Settings → Services](settings.md#services). |
| "“*address*” isn't a web address (it starts with http:// or https://)." | Write the address with `http://` or `https://`. |
| "it didn't accept the *token*." | The key is wrong, or was made for another account. Make a new one in the server. |
| "your account isn't allowed to upload (Settings → Users → your account → Can Upload)" | In Audiobookshelf, give the account permission to upload. Shown by **Check Connection**. |
| "Connected, but Audiobookshelf has no book library" | Make a book library in Audiobookshelf first. |
| "The audiobook was uploaded, but Audiobookshelf couldn't be asked to scan: …" / "The files were copied, but *server* couldn't be asked to scan: …" | The book is there; start the scan in the server yourself. |
| "The library folder “*folder*” isn't there. Is the server's shared folder open in the Finder?" (Mac) | On the Mac, open the shared folder in the Finder so it is mounted. |
| "“*folder*” can't be written to." | The folder is read-only, or your account may not write there. |
| "The *key name* couldn't be read from the keychain." (Mac) | The key stored in the Mac's Keychain is gone or locked. Enter it again in Settings → Services. |
| "its answer wasn't in the expected form." | The address isn't the server's own address, or the server is a version the program doesn't know. |
| "The upload couldn't be prepared in the temporary folder." | The disk the temporary files go to is full. |

On the web page, "The *token name* couldn't be kept: the config folder can't be written."
means the server can't write to `/config`: see
[Folders and permissions](#folders-and-permissions).

## A CD drive on another computer (Mac)

In the Mac's Settings → CDs, [A CD Drive on Another Computer](cds.md#a-drive-on-another-computer-mac)
shows these when the server's address or token isn't right:

| You see | What to do |
|---|---|
| "That isn't an address a server can have. Write it as “name:8080” or “https://name”." | Correct the address. |
| "The server at *name* can't be reached. Is it running, and is the address right?" | Check the server is on and the address is right. |
| "What is at that address doesn't answer as a SonusLibri server does. Is the address right, and the server up to date?" | The address points at something else, or the server is older than the Mac app. Update it. |
| "The server asks for a token. Create one in the server's Settings, under Access, and enter it here." | Every server reached over the network needs a token. Create one. |
| "The server doesn't know this token. Create a new one in the server's Settings, under Access, and enter it here." | A new token, a new password, choosing no password, or **Take the Token Away** ends a token. Create a new one. |
| "This server answers only its home network. Approve this network in Settings, Access, from a computer at home." | The Mac is on another network, such as a VPN. Approve it on the server's page; see [Who can reach the server](../setup-docker.md#who-can-reach-the-server). |
| "A token isn't sent to *name* over plain http, where anyone on the way could read it. Use an address that begins with https://." | A token is only sent in the clear within the home network. Reach the server over `https`. |
| "The server's book couldn't be read. Are this Mac and the server the same version?" | Update whichever is older. |

## Notifications

See [Notifications](settings.md#notifications) for the switches.

- On the Mac: "macOS has notifications turned off for SonusLibri." Use **Open Notification
  Settings…** and allow them. "macOS didn't show the notification: …" and "macOS didn't let
  SonusLibri ask to show notifications: …" show the reason macOS gave. Notifications work only
  when SonusLibri runs as an app (`SonusLibri.app`).
- On the web page, the browser asks only when you click **Allow Notifications…**. "This
  browser shows notifications only for pages opened at an https:// address or on the computer
  SonusLibri runs on." Open the page through HTTPS (a reverse proxy, see
  [Behind a reverse proxy](../setup-docker.md#behind-a-reverse-proxy-https)). "This browser
  blocks notifications from this page." Allow them in the browser's settings for the site,
  then reload the page.

## The AI models and Whisper (Mac)

For what the tab does, see [AI Models](settings.md#ai-models-mac).

| You see | Why, and what to do |
|---|---|
| "The Whisper model “*name*” isn't on this Mac any more: download it again in Settings → AI Models, or choose another there." | The model file was removed. Download it again, or choose Apple Speech Recognition. |
| "The Whisper model “*name*” couldn't be loaded: download it again in Settings → AI Models." | The file is damaged. Move it to the Trash and download it again. |
| "Whisper can't hear *language*." / "This Mac can't analyse speech in *language*." | The model or macOS has no speech recognition for that language. Choose another model: the tab says how many languages each hears. |
| "Whisper couldn't hear it (error *n*)." | Whisper failed on that audio. Try again, or choose another model. |
| "“*name*” couldn't be read: its length can't be read" / "its audio can't be converted for Whisper" / "… for the recogniser" | The file couldn't be prepared for listening. The file may be damaged. |
| "The model couldn't be fetched (the server answered *n*)." / "The model couldn't be fetched: …" / "The model didn't arrive whole. Try again." | The download failed. Check the internet connection and try again. |
| "What came from the model's address isn't a Whisper model." | The address gave something else. Download from the list again. |
| "The model can't be written: …" / "The model can't be written into *folder*." | The models folder can't be written to, or the disk is full. |

## The web page and Docker

Setting up the container is in [Installing SonusLibri](../setup-docker.md).

### The page doesn't load, or stops answering

- **The browser says it can't connect.** Check the container is running (on Unraid, the
  Docker tab) and that you use the right port (8080 at first). The address is the server's
  name or address, not `localhost`, unless you are on the server itself.
- **"The server can't be reached."** The page was open and the connection broke: the server
  stopped, restarted, or the network dropped. Reload the page when the server is back.
- **"This server doesn't answer to the name “*name*”. Open it by its address, or add the name
  in Settings, Access."** The page answers to addresses and to names that can't be public ones
  (such as `books.local`). A name of your own, behind a reverse proxy, must be added in
  Settings → Access. The proxy must pass the `Host` header through unchanged.
- **"This server answers only its home network. Approve this network in Settings, Access,
  from a computer at home."** This computer's address isn't on the server's home network,
  for example over a VPN. From a computer at home, open **Settings → Access → Who can reach
  this server** and **Approve Network** beside the address under **Turned away lately**, or
  add the network to **Other networks**.
- **"Only SonusLibri's own page may ask this."** The request didn't come from the page. Use the
  page itself for this.
- **"The request couldn't be answered (500)."** or other "The server answered *n*." The
  server had an error. See [How to report a problem](#how-to-report-a-problem).

### Signing in and access

- **The sign-in page keeps asking.** "That isn't the password." The password is case-sensitive.
- **"Too many wrong passwords. Wait a minute, then try again."** After several wrong tries
  from one address, that address waits a minute, even for the right password. Behind a
  reverse proxy, wrong tries are counted by the proxy's address, so one person's mistakes can
  hold everyone up for a minute.
- **"Sign in first."** Your sign-in ended: the server restarted, or the password was changed
  somewhere else. Sign in again.
- **"First choose in setup how this page is protected: with a password, or without one on
  purpose."** Finish the first-visit setup.
- **"Protect the page with a password first (Settings, Access). Without one, anyone on your
  network could make this computer run a program, send what it keeps to an address of their
  choosing, or let other networks in."** Settings that name programs, folders and servers, and
  **Other networks**, stay locked on a page without a password. Set a password. A page open to
  the network can't be given a password from itself: "A password can't be set from an open page. On the server, run `sonuslibri
  reset-password` (in Docker, start the container once with `RESET_PASSWORD=1`), then set one
  here." See [A forgotten password](../setup-docker.md#a-forgotten-password) and
  [Access](settings.md#access-web-page).
- **"A program's token can't change how the server is set up."** A token used by the Mac app
  can't change setup or settings. Do that on the server's own page, signed in with the
  password.
- **"Sign in with the password to create a token."** / **"…to take the token away."** Sign in first.
  Without a password: **"Only the server's own page can create a token."** Create it on the
  page, not from another program.
- **"Other programs need this server's token: create one on its page, in Settings under
  Access."** A program reached the server without its token. Create one in Settings → Access
  and enter it in that program.
- **"This page isn't protected by a password, so there is nothing to sign in with."** The
  page is open to everyone on the network.
- **"The password couldn't be kept: the config folder can't be written."** See
  [Folders and permissions](#folders-and-permissions). The same words end "…The token other
  programs use couldn't be taken away… It still lets a program in.": the token is still valid
  until `/config` can be written.
- **"The two passwords aren't the same."** Type the password again in both fields.

### Setup can't be finished

You see, on the first visit, "A folder SonusLibri must write to can't be written. Put that
right, then check again." and the **Start Using SonusLibri** button stays off. Fix the folder
(see below) and press **Check Again**.

### Folders and permissions

You see: "SonusLibri can't write to */library*: *reason*. Give that account the folder; in
Docker, set PUID and PGID to the folder's owner."

The *reason* is one of:

| Reason | What to do |
|---|---|
| "there is no such folder" | The folder isn't passed into the container. Add the folder in the container's settings (a path field on Unraid, a `-v` line in Docker). |
| "the folder can't be made (…)" | The folder above it can't be written to. |
| "it is a file, not a folder" | The path points to a file. Point it at a folder. |
| "the account SonusLibri runs as (user 99, group 100) may not write there" | The folder belongs to another account. On Unraid use `99` and `100` for `PUID` and `PGID`; elsewhere give them the numbers `id -u` and `id -g` print for the folder's owner, or change the folder's owner. |
| "It was named as read-only when the program was started." | The folder was passed in as read-only (for example `:ro`). It is fine for **Audio to add**, not for the others. |

The program tests a folder by writing a small file in it, so a share mounted from another
computer that says it is writable but isn't is found too. "The library's folder can't be
written to." and "“*path*” isn't in the source folder." come from the same causes.

### The CD drive inside the container

**Settings → CDs** (and the setup's **CD drives** step) lists the drives. A drive that can't
be used shows why, and its switch stays off:

- "The computer has the drive */dev/sr0*, but it isn't passed in to this container. Start the
  container with --device */dev/sr0*." Add the device (Unraid: the **CD drive** field). Run
  `ls /dev/sr*` on the server to see the drive's name.
- "The account SonusLibri runs as may not open */dev/sr0*. Add it to the group that owns the
  drive (usually cdrom; in Docker, --group-add with that group's number)." Check the drive's
  group with `ls -l /dev/sr0`.
- "No drive found: SonusLibri then works with audio files only. A drive plugged in later shows
  up here." There is none passed in. To add one by its device path, use **Add a Drive** and
  enter for example `/dev/sr1`. "*path* isn't a device." means the path is wrong. Setting the
  drive up is locked on a page without a password.
- "This program isn't watching any disc drive." This server isn't set up to watch a disc drive.
- "The disc couldn't be ejected: …" and "The drive can't be reached." The drive didn't answer.
  Try again.

See [CDs](settings.md#cds) and the drive's page in
[the installing page](../setup-docker.md#the-cd-drive).

### Programs and speech models

**Settings → Tools** shows "not found" beside a program that isn't there. FFmpeg, FFprobe and
whisper-cli come inside the image; "not found" there means the image is unusual or damaged.
Pull it again. If you run SonusLibri outside Docker, the message "*tool* wasn't found. Install
it (on Debian or Ubuntu: apt install *package*), or say where it is in Settings." says what to
install; entering a program's own path is locked on a page without a password.

A speech model that fails to download shows its reason under it in
[Speech models](settings.md#tools-web-page):

- "The model couldn't be fetched (the server answered *n*).", "The model couldn't be fetched: …"
  or "The model didn't arrive whole. Try again.": the download failed. Check the internet
  connection and try again.
- "What came from the model's address isn't a Whisper model.": the address gave something else.
  Download from the list again.
- "“*file*” isn't a model SonusLibri knows where to fetch.": the name isn't in the list.
- "The model can't be written: …" or "The model couldn't be removed: …": the `/models` folder
  can't be written, or its disk is full. A model takes 150 MB to 1.6 GB.

While a book is listened to, "Whisper can't hear *language*." means the model has no speech
recognition for that language: choose another model. "Whisper couldn't hear it (error *n*)."
means Whisper failed on that audio: try again, or choose another model. "“*name*” couldn't be
read: …" means the file couldn't be prepared for listening; it may be damaged.

A speech server or a speech command that you set up yourself can say "The speech server has no
address yet. Give one in Settings.", "The speech server answered with an error (*n*)", "The
speech command's program wasn't found. Check the command in Settings." or "The speech command
isn't set up for *language*. Add "*code*" to its languages in Settings if your model hears it."

### Check Library

**Check Library** looks for these problems; each finding has buttons to put it right
(see [The window](library.md#the-window)):

| Finding | What it is |
|---|---|
| **Missing Files** | Audio or pictures a book lists that are no longer in its folder. **Find the Files…** searches a folder for them by name; **Remove from the Book** lets the book go on without them. |
| **Half-Ripped Discs** | Discs whose ripping stopped part way. Insert the disc to go on from where it stopped. |
| **Discs Still to Import** | CD sets with discs not imported yet. |
| **Duplicates** | Books with the same title and author, or "One CD imported 2 times". |
| **Out of Date** | "Its audio changed since its audiobook was made", "Its details changed since its audiobook was made" or "Its audiobook files were moved or removed". **Update Details** or **Create Again**. |
| **Large Pictures** | Covers larger than Settings → General allows. **Make Smaller** scales them. |
| **Files No Book Uses** | "3 files no book uses" and "2 folders left by stopped rips". **Delete…** removes them; this can't be undone from there. |

"Nothing to fix" means all is well.

### Updating

Update as in [Updating](../setup-docker.md#updating): pull the new image, remove the old
container and start it again with the same folders. Your settings, library and models stay
in their folders. Things that can go wrong:

- **The library is "open in another copy" after an update or a crash.** Start the container
  with `--hostname sonuslibri` (the Unraid template does). Without it, the new container has
  a new name and the library is held for up to ten minutes.
- **A Mac says "Are this Mac and the server the same version?"** Update the older one.
- **A disc was being ripped when the container stopped.** Put the disc back in; the rip goes
  on from where it stopped.

## How to report a problem

Include:

1. **What you did**, step by step, and what you expected.
2. **What happened**: the exact words of any alert, status line or note, or a screenshot of
   it. The words are the best clue; please don't retype them from memory.
3. **Which version**: the Mac app or the web page in Docker, and, for Docker, whether it is on
   Unraid or plain Docker, and how the folders and the CD drive are passed in.
4. **Which book, disc or file**: for a disc, what the rip notes said ("AccurateRip: …",
   "CTDB: …"). For a file, its format (`.mp3`, `.m4b`, `.flac`) and size.
5. **On the web page**: what the browser says, and the container's log (on Docker,
   `docker logs sonuslibri`; the settings folder `/config` also keeps logs).
6. **For making and sending**: the quality chosen, whether the book is in one file or several
   and which server it is sent to.

Leave out passwords, tokens and keys. If a screenshot shows your own folder names or server
addresses, hide them first.
