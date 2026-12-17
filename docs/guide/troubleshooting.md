# Troubleshooting

Find the message you see, in the section for where you see it. Names and numbers in a message vary.

## CDs and drives

### No disc, or the drive isn't ready

> "There is no disc in the drive.", "The drive is getting ready. Try again in a moment.", "The drive
> isn't ready.", "The drive didn't answer.", "The disc was changed."

Wait a few seconds after inserting a disc, then try again. If the disc was changed during a rip, put it
back and import it again.

### The disc can't be read

> "The disc couldn't be read at this place (the drive reports a read error).", "The drive reports a fault
> of its own.", "This isn't an audio track.", "Sectors … can't be read"

Clean the disc and import it again. For a worn disc, use [careful reading](cds.md#careful-reading). If it
still fails, try another drive. A data track can't be ripped.

### The disc can't be imported, or may have read errors

> "The disc couldn't be imported", "Some tracks of disc 2 couldn't be imported", "Disc 2 wasn't read
> completely", "Disc 2 may have read errors"

The message lists the tracks in doubt. The other tracks are kept. Clean the disc and import it again.
See [What the checks tell you](cds.md#what-the-checks-tell-you).

### The drive won't let go of the disc

> "The drive is holding the disc: its tray is locked.", "The disc couldn't be ejected"

Close other programs that use the disc, then eject again.

### The disc stays in the drive after its import

> "Disc 5 is imported. Take it out and insert another disc of “*the book*”."

**Eject each CD when it's imported** is off in [Settings → CDs](settings.md#cds). For a server's drive,
change it on the server's page.

### Which disc is this?

| Message | What to do |
|---|---|
| "Is this disc 8 of *the book*? It is the next in order, but nothing says the disc's number…" | Import if it is. Otherwise click the right number in the row of discs, or type it in **Disc**, then import |
| "This disc seems to be from “*another book*”, not *this book*…" | Choose the right book. If the disc information is wrong, choose **Don't Use Disc Information** |
| "Disc 2 is already in *the book*." | Import it only to replace its tracks |
| "This disc is already in “*the book*” as disc 2" | Nothing: the disc is already imported |
| "The same disc is being ripped in the other drive" | Wait for that rip to end |

A disc waits while files are added or an audiobook is made.

### The drive watcher ejected my disc (Mac)

The [drive watcher](cds.md#the-drive-watcher-mac) ejects a disc it can't decide about, and its menu says
why. Open SonusLibri, insert the disc again and choose in Import CD.

### The library is open in another copy

> "This library is open in another copy of SonusLibri", "Discs can't be imported here"

Quit the other copy. If it crashed, wait up to ten minutes. In Docker, keep the container's hostname the
same: see [Updating](#updating).

### The drive shows "not in AccurateRip's list"

AccurateRip needs to know your drive's read offset. [Settings → CDs](settings.md#cds) shows a note for
each drive:

| Note | What to do |
|---|---|
| "looking it up on accuraterip.com…", "found on accuraterip.com" | Nothing |
| "not in AccurateRip's list: worked out from the first disc AccurateRip knows" | Nothing, or type the offset yourself |
| "accuraterip.com couldn't be reached: asked again at the next start" | Check the internet connection, or look it up again |
| "looking offsets up is off" | Turn the lookup on, or type the offset yourself |

## Ripping and rip checks

### The checks say they couldn't check

These are about the checks, not your rip:

| Message | Why, and what to do |
|---|---|
| "AccurateRip doesn't know this disc yet.", "The disc isn't in the CUETools database" | There is nothing to compare with |
| "None of the 18 tracks match (perhaps another pressing of the disc)", "CTDB: no track matches…" | Your disc is most likely another pressing |
| "AccurateRip couldn't be reached: …", "The CUETools database couldn't be reached: …" | Check the internet connection. Import again if you want the check |
| "AccurateRip knows this disc, but the drive's read offset is unknown, so it couldn't be checked" | Set the offset in [Settings → CDs](settings.md#cds) |
| "AccurateRip: no track could be checked" | No track had anything to compare with |
| "AccurateRip: the tracks as read couldn't be opened" | Import the disc again |
| "CTDB: the repaired tracks couldn't all be put in (…), so those stay as read" | A repair couldn't be saved. The tracks are as they were read |

### A track doesn't match

> "Track 7 doesn't match AccurateRip, where other rips of this disc agree on it: it may have read errors."

Listen to the track. If it is damaged, clean the disc and import it again, or use
[careful reading](cds.md#careful-reading). If it says "though it was read carefully", the disc itself is
probably damaged there.

### A track is shorter than the disc says

> "Track 4 is … shorter than on the disc: part of it may not have been read."

The drive gave up on part of the track. Clean the disc and import it again.

### A rip stopped part way

Insert the disc again, and the rip goes on.
[Check Library](adding-and-reviewing.md#check-library) lists these under **Half-Ripped Discs**.

### Earlier rips

> "“*name*” isn't 44.1 kHz 16-bit stereo audio as read from a CD.", "*name* couldn't be checked"

Only exact CD audio can be [checked](cds.md#earlier-rips). The files are added anyway.

## Adding files

| Message | Why, and what to do |
|---|---|
| "“*name*” doesn't contain audio that can be read." | It isn't an audio file |
| "“*name*” is protected (for example an Audible .aa/.aax file) and can't be added." | Use an unprotected copy |
| "“*name*” can't be read: …" | The file is damaged or in an unusual format |
| "Some files couldn't be added" | The message lists them. The others were added |
| "No audio files in “*name*”" | The folder has no audio |
| "Music isn't open…" (Mac) | Select downloaded tracks in the Music app first |
| "Made audiobooks can be added once this is done" (Mac) | Wait for the running work to end |
| "No audiobooks found in what was chosen" (Mac) | Choose `.m4b` files |
| "“*name*” isn't an audio file SonusLibri reads, so it wasn't taken." (web page) | The file's type isn't supported |
| "“*name*” isn't in the source folder." (web page) | The file is gone, or the folder isn't passed in: see [Folders and permissions](#folders-and-permissions) |

### The library's folders couldn't be made

> "The library's working folder (.sonuslibri) couldn't be created.", "The library's folder for added audio
> couldn't be created.", "The library's folder can't be written to."

Check that the library folder exists, that you may write to it, and that the disk isn't full. In Docker, see
[Folders and permissions](#folders-and-permissions).

### Some books couldn't be saved

Free some disk space, or check that the library folder can be written to. Then change something in the book
to save it again.

### Added files couldn't be moved to the Trash (Mac)

The files listed were left where they are. Remove them yourself.

## Chapters

### No chapters were found by listening

| Message | Why, and what to do |
|---|---|
| "No speech recogniser is switched on.", "Chapters can't be found by listening on this server." | On the web page, turn on **Whisper** in [Settings → Services](settings.md#services) and download a model in [Settings → Tools](settings.md#tools-web-page) |
| "*Book*: no chapter headings heard while ripping (the reader may not say them)" | Use [a catalogue's list](chapters.md#fetch-chapters). On the Mac, you can also use [pauses](chapters.md#find-chapters-from-pauses-mac) |
| "*Book*: 3 tracks couldn't be analysed (*reason*)" | The other tracks were analysed |
| "*Book* wasn't analysed: no language chosen" | Run **Find Chapters** again and choose the language |
| "It doesn't sound like *Finnish*, the language speech recognition is ready for." | Choose the book's language, or download a model that knows it |

### Chapters are in the wrong place

> "Numbers 4, 7 weren't heard: those chapters are inside the one before"

Correct them in [Review](adding-and-reviewing.md#review), or [by hand](chapters.md#editing-chapters).

### The chapter list from a catalogue didn't load

> "No catalogue that is switched on has chapter lists.", "That isn't one of the books found for this
> book. Search again.", "The chapter list couldn't be loaded: …"

Turn on AudioSilo or Audible in [Settings → Metadata](settings.md#metadata), and search again.

## Fetch Metadata and covers

| Message | Why, and what to do |
|---|---|
| "No Catalogue Chosen" | Turn one on beside the search field, or in [Settings → Metadata](settings.md#metadata) |
| "No Books Found", "No match in the catalogues" | Change the title or author and search again |
| "Couldn't reach the catalogues", "*Name* couldn't be reached: …" | Check the internet connection, and try again later |
| "No Covers Found", "No Cover Plugins Are On" | Turn on more catalogues in [Settings → Metadata](settings.md#metadata) |
| "*Source*'s picture couldn't be downloaded: …" | Choose another cover, or [add your own](metadata.md#covers) |
| "That isn't a picture that can be read. JPEG and PNG pictures work." | Convert the picture |
| "*Service*'s answer wasn't in the expected form." | The service has changed or has trouble. Try again later |
| "Nothing was changed: the book had everything chosen already." | Nothing is wrong |

### Writing details back into the files

> "“*name*” isn't an MPEG-4 audio file (.m4b or .m4a)…", "“*name*” doesn't hold AAC audio…", "The files
> this book was added from can't be updated."

Only MPEG-4 files with AAC audio can be updated, and only where you added them from. On the web page, they
must be in a folder the server adds from. See [Writing details back](metadata.md#writing-details-back).

## Making audiobooks and the queue

| Message | Why, and what to do |
|---|---|
| "Nothing to create" | The book has no audio yet |
| "Not enough space" | Free some space, or choose another folder in [Settings → Output](settings.md#output). The largest part is written twice, so it needs its size once more |
| "The folder for “*book*” can't be created" | The audiobooks folder can't be written to. Check it in [Settings → Output](settings.md#output) |
| "The audio couldn't be read: …", "The file "*name*" appears to be damaged and can't be read" | Import the disc again, or replace the file |
| "The audiobook couldn't be written: …" | The disk is full, or the folder can't be written to |
| "These audio settings (…) aren't supported by the encoder." | Choose another [quality](making-audiobooks.md#quality) |
| "HE-AAC can't be made here (this FFmpeg has no libfdk_aac)…" (web page) | Nothing is wrong: the book is made as AAC, at twice the size. See [HE-AAC](../setup-docker.md#he-aac) |
| "“*name*” can't be moved to the Trash (…), so it was left as it was." (Mac) | Remove the old file yourself |
| "Paused: nothing waiting starts" | Click **Run** in [the queue](making-audiobooks.md#queue) |

### An audiobook was made but is gone from where it was

Create it again. [Check Library](adding-and-reviewing.md#check-library) lists such books under **Out of Date**.

### Playing a file (web page)

> "This file can't be played here.", "The file isn't where the library keeps it.", "FFmpeg is needed to
> play this file here, and it wasn't found."

If FFmpeg is missing, see [Programs and speech models](#programs-and-speech-models). If the file is missing,
run [Check Library](adding-and-reviewing.md#check-library).

## Sending to a home server

A book that didn't arrive stays in the library. The message gives the reason:

| Reason | What to do |
|---|---|
| "*Server* isn't set up yet: Settings still needs *…*." | Fill it in under [Settings → Services](settings.md#services) |
| "“*address*” isn't a web address (it starts with http:// or https://)." | Write the address with `http://` or `https://` |
| "Nothing was sent: *server* isn't answering (…)." | Check that the server is running and that its address is right. SonusLibri asks before it uploads |
| "Nothing was sent to *server*: it didn't accept the *token*." | Make a new token in the server |
| "your account isn't allowed to upload (Settings → Users → your account → Can Upload)" | Allow it in Audiobookshelf |
| "your account isn't allowed to replace books (Settings → Users → your account → Can Update and Can Delete)" | Allow both in Audiobookshelf, or delete the book there and send it again |
| "it's already there." | Delete the book in Audiobookshelf, with its files, and send it again |
| "it would go inside the folder of “*book*” there…" | Audiobookshelf takes the author's folder for one book, because audio files lie loose in it. Move them into a folder of their own on the server and scan |
| "the server can't write to this library's folder." | Give Audiobookshelf the right to write there, on the server |
| "Connected, but Audiobookshelf has no book library" | Make a book library in Audiobookshelf |
| "The audiobook was uploaded, but Audiobookshelf couldn't be asked to scan: …" | The book is there. Start the scan in Audiobookshelf |
| "The library folder “*folder*” isn't there…" (Mac) | Open the shared folder in the Finder |
| "“*folder*” can't be written to." | Your account may not write there |
| "The *key name* couldn't be read from the keychain." (Mac) | Enter the token again |
| "its answer wasn't in the expected form." | Check the address. It may belong to something else |
| "The upload couldn't be prepared in the temporary folder." | Free some disk space |
| "The *token name* couldn't be kept: the config folder can't be written." (web page) | Make `/config` writable: see [Folders and permissions](#folders-and-permissions) |

## A CD drive on another computer (Mac)

| Message | What to do |
|---|---|
| "That isn't an address a server can have. Write it as “name:8080” or “https://name”." | Correct the address |
| "The server at *name* can't be reached…" | Check that the server is on and the address is right |
| "What is at that address doesn't answer as a SonusLibri server does…" | Correct the address, or update the server |
| "The server asks for a token…", "The server doesn't know this token…" | Create a token on the server's page, in **Settings → Access**, and enter it |
| "This server answers only its home network…" | Approve this Mac's network on the server's page: see [Who can reach the server](../setup-docker.md#who-can-reach-the-server) |
| "This server's CD drive isn't shared…" | Turn on **CD drive** under **Share with other programs** on the server's page, in **Settings → Access** |
| "Waiting for your Mac" (web page) | Open SonusLibri on the Mac, or choose to listen here under [Settings → Access](settings.md#access-web-page) |
| "Chapters are listened to on your Mac, and it hasn't connected yet…" (web page) | Open SonusLibri on the Mac and turn on **Listening** under **Share with the Server**, in **Settings → Services** |
| "A token isn't sent to *name* over plain http…" | Use an `https://` address outside your home network |
| "The server's book couldn't be read. Are this Mac and the server the same version?" | Update the older one |

## Notifications

- On the Mac, if macOS has notifications turned off for SonusLibri, click **Open Notification Settings…** in
  [Settings → Notifications](settings.md#notifications) and allow them.
- On the web page, click **Allow Notifications…** in [Settings → Notifications](settings.md#notifications).
  If the browser blocks them, allow them in the browser's settings for the site and reload the page.
- On the web page, notifications need an `https://` address: see
  [Behind a reverse proxy](../setup-docker.md#behind-a-reverse-proxy-https).

## The AI models and Whisper

| Message | What to do |
|---|---|
| "The Whisper model “*name*” isn't on this Mac any more…" (Mac) | Download it again, or choose another |
| "The Whisper model “*name*” couldn't be loaded…" (Mac) | Move it to the Trash and download it again |
| "Whisper can't hear *language*.", "This Mac can't analyse speech in *language*." | Choose another [model](chapters.md#whisper-models) |
| "Whisper couldn't hear it (error *n*)." | Try again, or choose another model |
| "“*name*” couldn't be read: …" | The file may be damaged |
| "The model couldn't be fetched…", "The model didn't arrive whole. Try again." | Check the internet connection and download again |
| "What came from the model's address isn't a Whisper model." | Download again |
| "The model can't be written: …" | The disk is full, or the models folder can't be written to |
| "The speech server has no address yet…" (web page) | Enter it in [Settings → Services](settings.md#services) |
| "The speech command isn't set up for *language*…" (web page) | Add the language's code to the command's languages, if your model knows it |

## The web page and Docker

### The page doesn't load, or stops answering

| Message | What to do |
|---|---|
| The browser can't connect | Check that the container runs, and that you use the server's address and the right port (8080 at first) |
| "The server can't be reached." | The server stopped or the network dropped. Reload the page when it is back |
| "This server doesn't answer to the name “*name*”…" | Open the page by its address, or add the name in [Settings → Access](settings.md#access-web-page). A reverse proxy must pass the `Host` header through |
| "This server answers only its home network…" | From a computer at home, click **Approve Network** in [Settings → Access](settings.md#access-web-page) |
| "The request couldn't be answered (500)." | [Report it](#how-to-report-a-problem) |

### Signing in and access

| Message | What to do |
|---|---|
| "That isn't the password." | Type it again; upper and lower case matter. See [A forgotten password](../setup-docker.md#a-forgotten-password) |
| "Too many wrong passwords. Wait a minute, then try again." | Wait a minute. Behind a reverse proxy, this counts everyone's attempts together |
| "Sign in first." | The server restarted or the password changed. Sign in again |
| "Protect the page with a password first (Settings, Access)…" | Set a password to unlock this setting |
| "A password can't be set from an open page…" | See [Adding a password later](../setup-docker.md#adding-a-password-later) |
| "A program's token can't change how the server is set up." | Change it on the server's own page |
| "Other programs need this server's token…" | Create one in [Settings → Access](settings.md#access-web-page) and enter it in the program |
| "The password couldn't be kept: the config folder can't be written." | Make `/config` writable: see [Folders and permissions](#folders-and-permissions) |
| "The token other programs use couldn't be taken away… It still lets a program in." | The token still works. Make `/config` writable, then take it away again |

### Folders and permissions

> "SonusLibri can't write to */library*: *reason*."

Setup can't be finished until this is fixed. Then click **Check Again**.

| Reason | What to do |
|---|---|
| "there is no such folder" | Pass the folder in: a path field on Unraid, a `-v` line in Docker |
| "the folder can't be made (…)" | Make the folder above it writable |
| "it is a file, not a folder" | Correct the path |
| "the account SonusLibri runs as (user 99, group 100) may not write there" | Set `PUID` and `PGID` to the folder's owner, or change the owner. On Unraid, use `99` and `100` |
| "It was named as read-only when the program was started." | Remove `:ro`. Only **Audio to add** can be read-only |

### The CD drive inside the container

| Message | What to do |
|---|---|
| "The computer has the drive */dev/sr0*, but it isn't passed in to this container…" | Add `--device /dev/sr0`, or fill in the **CD drive** field on Unraid |
| "The account SonusLibri runs as may not open */dev/sr0*…" | Add the account to the drive's group (`ls -l /dev/sr0` shows it) with `--group-add` and the group's number |
| "No drive found: SonusLibri then works with audio files only…" | Pass the drive in, or add it by its path with **Add a Drive** |
| "*path* isn't a device." | Correct the path |
| "The drive can't be reached.", "The disc couldn't be ejected: …" | Try again |

See [The CD drive](../setup-docker.md#the-cd-drive).

### Programs and speech models

FFmpeg and whisper.cpp are inside the image. If [Settings → Tools](settings.md#tools-web-page) says "not
found", pull the image again.

Outside Docker, "*tool* wasn't found" also says which package to install. Or enter the program's path in
[Settings → Tools](settings.md#tools-web-page).

### Check Library

[Check Library](adding-and-reviewing.md#check-library) finds missing files, half-ripped discs, duplicates,
outdated audiobooks and leftover files, and offers a fix for each.

### Updating

See [Updating](../setup-docker.md#updating) for the steps.

- **The library is "open in another copy" after an update or a crash.** Start the container with
  `--hostname sonuslibri`, or wait up to ten minutes. The Unraid template has it already.
- **"Are this Mac and the server the same version?"** Update the older one.

## How to report a problem

[Open an issue](https://github.com/mleinus/sonuslibri/issues/new) with:

1. What you did, and what you expected.
2. What happened, with the exact words or a screenshot.
3. The version, and whether it is the Mac app, Unraid or Docker.
4. For a disc, what the rip notes said. For a file, its format and size.
5. For Docker, the log: `docker logs sonuslibri`.

Leave out passwords and tokens, and hide private folder names and addresses in screenshots.
