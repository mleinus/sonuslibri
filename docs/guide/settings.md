# Settings

On the Mac, **SonusLibri → Settings…** (⌘,) opens the Settings window. On the web page,
**Settings** is at the bottom of the sidebar. A change takes effect at once; there is nothing to
save.

On the Mac, the tabs are **General**, **Output**, **Services**, **Notifications**, **Metadata**,
**CDs** and **AI Models**. On the web page, the tabs are **General**, **Output**, **Notifications**,
**Metadata**, **CDs**, **Services**, **Tools** and **Access**: the same tabs in a slightly
different order, without AI Models, and with Tools and Access for what the server needs.

Each feature that comes as a [plugin](addons.md) (a catalogue, a disc reader, a rip check, a
server) has a switch in the tab it belongs to, and its own settings under the switch while it
is on. A plugin that is off is left out everywhere; its settings are kept for when it is on
again. Every plugin is on until you turn it off, except the services that send books to a
server and the Speech Command, which start off.

On the web page, a setting that makes the server run a program, use a folder or contact an
address of your choosing is locked until the page has a password, since anyone on the network
could otherwise change it. A note on the setting says so. See [Access](#access-web-page).

## General

![Settings → General on the Mac](images/mac-settings-general.png)

How added files are read, how details are written into the made file, how pictures are kept,
and what happens to the audio a book was made from.

| Setting | What it does |
|---|---|
| **Library folder** (Mac) | Where the library is: an Author / Title folder per book. The default is `~/Music/SonusLibri`. **Choose a Folder…** picks another, which the window then opens as the library. Folders of audio put here by hand become books too. Removing a book moves its folder to the Trash |
| **Name added files by** | Chapters from added files are named by **Their Title Tags** (the default) or **Their File Names** |
| **Split added files at their own chapter marks** | An added file that already has chapters, such as an `.m4b`, becomes one chapter per mark, named as in the file. On at first |
| **Write the author as** | Which tag of the made file holds the author: **Album Artist**, **Artist** (the default) or **Composer**. Players read the author and narrator from different tags, so change this if yours shows them wrongly |
| **Write the narrator as** | The same choice for the narrator. **Album Artist** is the default |
| **Name one-file-per-chapter files by** | For books made with One File per Chapter: **Chapter Name** (the default), or **Book Title and Number** |
| **Scale covers and chapter pictures down to** | Pictures larger than this are scaled down, keeping their shape, as they are added. Choices: **1000 × 1000 at Most**, **1500 × 1500 at Most** (the default, plenty for players and phones), **2000 × 2000 at Most**, **3000 × 3000 at Most**, **Keep Them as They Are** |
| **Behind chapter pictures** | The colour a chapter picture that isn't square is set on. White at first |
| **Once an audiobook is made → What it was made from** | What happens to the working audio (ripped CD tracks, or the library's copies of added files) once an audiobook is made. **Ask Each Time** (the default); **Keep Them**, so the book can be changed and made again; **Clear the Working Audio**; **Clear It and Trash the Added Files Too**, which also moves the files you added to the Trash. The book itself stays in the library as the audiobook you made, so it can still be sent to a server |
| **Send new audiobooks to a server** (Mac) | A switch for each server that is set up, **Send it to** the server's name: the same switch as in [Services](#services). With none set up, **Set Up in Services…** opens that tab |
| **Once it is sent** (Mac) / **Once it is sent to a server** (web page) | What happens to a book once its audiobook has reached the servers it goes to: **Keep the Book on This Mac** (on the web page, **Keep the Book Here**), the default, or **Remove the Book and Its Files** |

On the Mac, **Once it is sent** shows once a server is switched on. On the web page it sits with
**Once an audiobook is made**.

On the web page there is no library folder setting: the library is where the server was set up
and is shown under [Output](#output), in **Folders**.

## Output

| Mac | Web page |
|---|---|
| ![Settings → Output on the Mac](images/mac-settings-output.png) | ![Settings → Output on the web page](images/web-settings-output.png) |

Where made audiobooks are put, and what their folders and files are called.

| Setting | What it does |
|---|---|
| **Put each book in folders of its own** | On at first. Each book goes in folders named by **Folders**, inside the audiobooks folder. Off, every file goes straight into that one folder |
| **Folders** | A pattern for the folder names, built from tags. Greyed out while the switch above is off |
| **File names** | A pattern for the file names, built from tags |
| **Level the volume of new books** | Off at first. [Levels](making-audiobooks.md#level-the-volume) every disc and file of a new book to −18 LUFS, so the reader doesn't get louder or quieter between discs. Each book's own Audiobook Options can choose otherwise |
| **Audiobooks go to** (Mac) | Where made audiobooks (M4B) are written: **A Folder…** (shown as the folder chosen; your Desktop at first) or **Ask Each Time** |
| **Send to Books** (Mac) | Adds each finished audiobook to the Books app. On at first |

**Folders** and **File names** are patterns. Tags are inserted from the **Add Tag** menu (the
**+** button on the Mac): **Author**, **Title**, **Series**, **Number in Series**, **Narrator**,
**Year**, **Genre** and **Part Number**. A `/` starts a folder inside the one before. Text in
`[ ]` is left out when a tag in it is empty. Leave a field empty for the standard names:

- Folders: `<author>/[<series>/][Book <series#> - ]<title>`
- File names: `<title>[, Part <part>]`

An example of what the pattern makes is shown under the fields. A pattern is kept when it can
be used; otherwise a line says what is wrong, and the earlier pattern stays in use. A folder
pattern can't contain `<part>` (it numbers a book's files, so it goes in **File names**), and a
file name can't contain a `/`. More in [Where audiobooks are made](making-audiobooks.md#where-audiobooks-are-made).

On the Mac, a pattern is kept when you press Return or leave the field. **Use the Standard
Names**, at the bottom of the **+** menu, empties the field.

On the web page, the **Folders** card lists where the server keeps things:

| Folder | What it is |
|---|---|
| **Library** | The library. Set when the server was started |
| **Audiobooks** | Where made audiobooks are written. Can be changed here unless it was given when the program was started |
| **Source: …** | A folder of audio the server may add files from. Set when the server was started; it can be read-only |

Each folder has a tick, or a warning that says why it can't be written to (for a folder that
must be). **Check Again** looks again, and a line says which account SonusLibri runs as, which
is the account that needs access to the folders.

## Services

![Settings → Services on the Mac](images/mac-settings-services.png)

Services are the servers made audiobooks are sent to: **Audiobookshelf**. The tab starts
empty. See also [Sending to a server](making-audiobooks.md#send-to-server).

| Setting | What it does |
|---|---|
| **Add Service** | A menu of the services not added yet. A service you pick appears with its settings and is switched on. With none added, a message says which can be added |
| **Remove Service** | Stops sending to the service and takes it out of the tab. Its address and key are kept, should it be added again |
| **Send books by** | **Uploading them** (needs only the address and token) or **Copying them into its folder** (needs the server's library folder open on this computer) |
| **Address** | Where the server answers, as you open it in a browser |
| **API token** | The key SonusLibri uses with the server. The help text says where to find it on that server. It is never shown again, and can be replaced. On the Mac, it is kept in the Mac's keychain; **Save** keeps it and **Remove** takes it away. On the web page, it is kept on the server; **Forget** takes it away |
| **Library** (uploading) | The Audiobookshelf book library uploads go to. **Check Connection** lists them; pick one |
| **Library folder** | The folder the server's book library reads, as this computer sees it (a shared folder from the server). Used when copying. On the Mac, **Choose…** opens a folder panel |
| **Check Connection** | Asks the server whether the address and key work, and, when copying, whether the library folder is there. A line says what it found |
| **Send each new audiobook here** | The service's switch: each new audiobook is sent there once it is made. It can't be switched on until what the service needs is filled in; a line says what is missing |

On the Mac, books made earlier can be sent from the library: select them and click **Send** in
the toolbar, or right-click them and choose **Send to** the service. On the web page, **Send to**
the service is under the made files in the book's **Audiobook** section.

On the Mac, a service shows **Library** while it uploads and **Library folder** while it copies.

On the web page, each service is a card with its switch at the top right, next to **Remove
Service**. Its settings show while it is on, and **Library** and **Library folder** both show.
Only Audiobookshelf has **Check Connection** there. Setting the address, key, library and library
folder is locked until the page has a password.

On the web page, **Services** also holds the programs that hear speech on the server. Each is a
card with a switch and its settings while it is on. The first one that is on and ready is the
one that listens when chapters are found by listening. Their models are fetched under
[Tools](#tools-web-page). Their settings:

| Setting | What it does |
|---|---|
| **Whisper** → **Models folder** | Where the model files (`ggml-….bin`) are. `/models` in Docker. Locked until the page has a password |
| **Whisper** → **Model** | Which model file in the folder it hears with. "No model in the folder yet" until one is there |
| **Whisper** → **Processor threads** | From 1 to 32, 4 at first. More is faster, up to the processor's cores |
| **Speech Server** → **Server address** | A transcription server you run yourself (one that speaks the common `/v1/audio/transcriptions` interface), as `http://host:port`. The sound of the book is sent to it. Locked until the page has a password |
| **Speech Server** → **Model** | The model's name as that server knows it. Empty for the server's own choice |
| **Speech Command** → **Command** | A program of your own that writes subtitles (SRT). Off at first. Write `{input}`, `{language}` and `{output}` where the sound file, language code and output file go. Locked until the page has a password |
| **Speech Command** → **Languages** | The codes of the languages it hears, with commas between, such as `fi, en, sv` |

## Notifications

| Mac | Web page |
|---|---|
| ![Settings → Notifications on the Mac](images/mac-settings-notifications.png) | ![Settings → Notifications on the web page](images/web-settings-notifications.png) |

For work that can take a while, so you can be away meanwhile.

| Setting | What it does |
|---|---|
| **Show a notification when → An audiobook is made** | On at first |
| **A CD is imported** | On at first. On the Mac it reads "A CD is imported, in this Mac's drive or the server's" |
| **Chapters are found by listening** | On at first |
| **Added books are prepared** | On at first |
| **Books are sent to a server** | On at first |
| **Sounds → When an audiobook is made** | The sound played then: **Two-Tone Chime** (the default), **Short Chime** or **No Sound**. On the Mac, the sounds macOS has are listed too, and so are your own short sounds in the Sounds folder of your Library folder |
| **When a disc or files are added** | The sound played then. **Short Chime** at first. The same choices |

On the Mac, choosing a sound plays it. macOS asks once whether SonusLibri may show
notifications. If they are turned off, the tab says "macOS has notifications turned off for
SonusLibri." with **Open Notification Settings…**, which opens System Settings where they are
turned on. If a notification can't be shown, the Dock icon bounces and the chime plays instead.

On the web page, the notification is shown by the browser, while SonusLibri is open in a tab
or window you aren't looking at. The **This browser** card says where that stands:

| Message | What it means |
|---|---|
| "This browser shows notifications only for pages opened at an https:// address or on the computer SonusLibri runs on." | Browsers allow notifications only on `https://` pages (and on `localhost`). Put the server behind a [reverse proxy](../setup-docker.md#behind-a-reverse-proxy-https) for them |
| "This browser hasn't been asked yet…", with **Allow Notifications…** | Click it and the browser asks for permission |
| "This browser shows SonusLibri's notifications." | Permission is given |
| "This browser blocks notifications from this page." | Allow them in the browser's settings for this site, then reload the page |

On the web page, the sounds are a few notes the page plays itself. A browser keeps a page
silent until you have clicked or typed in it, so a sound before that isn't heard.

## Metadata

![Settings → Metadata on the Mac](images/mac-settings-metadata.png)

Where book details come from, and what is done with books when they are added.

On the Mac, the tab starts with **Catalogues**. On the web page, each catalogue is a card at
the top of the tab, with its switch and, while it is on, its own settings and an **About this
feature** note with its version.

| Setting | What it does |
|---|---|
| **AudioSilo** | Open audiobook data: narrators, recordings, genres and chapter names with times. A switch |
| **Audible** | Audiobook details: readers, series numbers, large covers and chapter names with times. A switch |
| **Audible** → **Audible store** | Each store has a catalogue of its own, so a book sold in only one country is found in that store. **United States** (the default), **United Kingdom**, **Canada**, **Australia**, **India**, **Germany**, **France**, **Italy**, **Spain**, **Brazil** or **Japan** |
| **Apple Books** | Audiobooks in Apple Books: large covers, descriptions and publisher copyright. A switch |
| **Open Library** | Printed editions: first publishing year, subjects and covers. A switch |
| **Finna** | Finnish libraries: each audiobook edition with its reader, number of CDs, playing time, publisher and genres. Also used when a CD set is looked up. A switch |
| **Suomalainen Kirjakauppa** | Details and covers of Finnish books. A switch |
| **When books are added → Fill empty details from the files' own tags** | On at first. Album becomes the title, artist the author, composer the narrator, plus genre and year. Nothing you typed is replaced |
| **Prepare added books automatically** | On at first. A book added from files is analysed in the background: first its opening, to recognise it, then the whole book for its chapters. Nothing is filled in until you review it. Off, nothing runs until Find Chapters is asked. See [How added books are prepared](adding-and-reviewing.md#how-added-books-are-prepared) |
| **Finding chapters → Listen only after long pauses** | On at first. A chapter heading is said after a pause, so only the start of each file and a short while after each pause of 2 seconds or more is heard. This takes a fraction of the time. Turn it off to hear every file whole, should a book's headings be missed |
| **Detect the title, author and reader from the start of a book** | On at first. What the reader says at the start is offered in the book's review |
| **Also look the book up in the catalogues** | On at first. Only the title heard is sent, so the book, the spelling of the names and its chapter names can be offered as they are written there. Needs the switch above |
| **Take each detail from** | One menu each for **Title**, **Author**, **Narrator**, **Series**, **Genres**, **Year**, **Language**, **Description**, **Cover** and **Chapters**: **Automatic** (the default) or one of the catalogues that offers that detail. It is used when that catalogue is among the books you select in Fetch Metadata; otherwise the next one that has the detail is used. You can still change any detail in Fetch Metadata |

A catalogue that is off is never asked, by Fetch Metadata or when a set of CDs is looked up.
Which of the catalogues that are on a search asks is chosen in Fetch Metadata's catalogue
menu. Names heard are always compared with those of your own books and those seen in the
catalogues before. More in [The catalogues](metadata.md#the-catalogues) and
[Finding chapters by listening](chapters.md#find-chapters).

## CDs

![Settings → CDs on the Mac](images/mac-settings-cds.png)

How discs are imported, which reader reads them, what is checked afterwards, and where a disc
is looked up. See also [CD settings](cds.md#cd-settings).

| Setting | What it does |
|---|---|
| **Importing → Rip as Apple Lossless (an exact copy of the disc)** | Off at first. An exact copy instead of AAC, several times as large. Discs are ripped as audiobooks, in the audiobook quality unless this is on |
| **Eject each CD when it's imported** | On at first |
| **Import the next disc of a set as soon as it's inserted** | On at first. A disc of a set already in the library rips without Import CD |
| **Analyse each audiobook disc for chapters once it's ripped** | On at first. While the next disc rips, the last one is heard for chapter headings, so Find Chapters has them ready when the set is in |
| **Read discs with** (Mac) | Shown when more than one reader is on: the **macOS CD Reader** or the **Careful CD Reader** |
| **macOS CD Reader** (Mac) | Reads audio CDs through macOS, as fast as the drive allows. A switch |
| **Careful CD Reader** (Mac) | Reads each track twice and compares, re-reading spots that differ: for scratched or worn discs. Slower. A switch. It also reports spots that never read the same twice |
| **Careful CD Reader** → **Read a spot that differs up to** | From 2 to 40 more times, 10 at first. More tries help a damaged disc and take longer when a spot never reads the same |
| **Careful CD Reader** → **Read a track only once when AccurateRip confirms it** | On at first. A track other people's rips agree on was read exactly, so reading it again changes nothing |
| **Careful CD Reader** → **Read tracks the macOS reader gets wrong again, carefully** | On at first. While the macOS CD Reader reads the discs, a track it can't read, or one AccurateRip, the CUETools database or the length check doubts, is read again with the Careful CD Reader before the disc comes out. The Careful CD Reader itself must be on |
| **CD Drive** (web page) | The server's own reader: reads each track from the drive twice and compares, re-reading spots that differ. A switch, with the same **Read a spot that differs up to** and **Read a track only once when AccurateRip confirms it** as above |
| **Disc Databases** | Names a disc and its tracks from MusicBrainz and CDDB servers such as gnudb and freedb. A switch, with its list of **Lookup services** (below) |
| **Track Length Check** | After a disc is ripped, checks that each track is as long as the disc says and tells you when one is cut short. A switch |
| **AccurateRip** | Checks each ripped track against other people's rips of the same disc (accuraterip.com). A switch. Only the disc's ID is sent |
| **AccurateRip** → **Look up drives' read offsets on accuraterip.com** | On at first. Each drive model reads a few samples early or late; AccurateRip lists the correction for most |
| **AccurateRip** → **Drive read offsets** | The offset of each drive, in samples (−5000 to 5000), looked up once and remembered. See below |
| **CUETools Database** | Checks the ripped disc against other people's rips in the CUETools database (db.cuetools.net). It knows many discs AccurateRip doesn't, and finds the drive's offset by itself. A switch. Only the disc's table of contents is sent, and nothing for a disc AccurateRip has already confirmed |
| **CUETools Database** → **Repair read errors from the database** | On at first. When a ripped disc differs from the other rips, the wrong samples are put right from the database's repair data, if the mended disc then matches exactly |

**Lookup services.** An inserted CD is looked up on these services from the top. When one
doesn't know the disc or doesn't answer, the next is tried. At first the list is MusicBrainz,
freedb (dBpoweramp) and gnudb. Each has a switch.

On the Mac, the list has buttons: **Add a Service** (a menu of **MusicBrainz Server** and
**CDDB Server**), a button that removes the selected service, **Try it earlier** and **Try it
later** (or drag a service), and **Restore Defaults**. The selected service has **Kind**,
**Name**, **Address** and, for CDDB, **Greeting email**: some CDDB servers, like gnudb, only
answer when the greeting carries an email address. It is sent to that server only; left blank,
a generic greeting is sent.

On the web page, the list has a switch and a remove button for each service, and **Add a
Service** opens a form with **Kind**, **Name**, **Address** and, for CDDB, **Greeting**.
Services can't be reordered there. The list is locked until the page has a password.

**Drive read offsets.**

On the Mac, **Drives connected now** lists the drives with a note on
where the offset came from (remembered, found on accuraterip.com, not in AccurateRip's list
and so worked out from the first disc AccurateRip knows, or accuraterip.com couldn't be
reached). **Look Up Again** asks AccurateRip again. Each offset can be typed over for a drive
AccurateRip doesn't list. **Used before** lists drives connected earlier. The minus button
forgets an offset, and it is looked up again at the next start. Drives are checked each time
the app starts and when a disc goes in.

On the web page, the offsets are a list of drive names and offsets with a remove button each,
and a row to add one (**Drive, as it names itself**, the offset, **Add**). The **CD drives**
card (below) shows them beside each drive.

### A CD drive on another computer (Mac)

**A CD Drive on Another Computer** makes this Mac steer the CD drive of a SonusLibri server
(Linux or Docker). Import CD then offers its drive beside this Mac's, and the disc is ripped
there. See [A drive on another computer](cds.md#a-drive-on-another-computer-mac).

| Setting | What it does |
|---|---|
| **Address** | The server's address, such as `server:8080` |
| **Token** | A token created on the server's page, in Settings under Access. Every server reached over the network needs one. Kept in the Keychain |
| **Rip discs to** | **This Mac**: after each disc its book comes over into this Mac's library, files as they were ripped, and once all its discs are in, it is taken off the server. Or **The Server** (shown with the server's name once an address is given): the book stays in the server's library |
| **Check Connection** | Asks whether the address and token work. Greyed out until an address is given |

### Drive Watcher (Mac)

| Setting | What it does |
|---|---|
| **Start Drive Watcher** | Quits the app and keeps watching the drive from the menu bar: it rips every audio CD that goes in without the window. It looks the disc up, rips it into the library (the next disc of a set into the same book) and ejects it. Greyed out while the library is busy. Its settings are on a page in your browser that only this Mac can open |

See [The drive watcher](cds.md#the-drive-watcher-mac).

### CD drives (web page)

The **CD drives** card lists the drives the server has.

| Setting | What it does |
|---|---|
| A drive's switch (**Use** the drive) | Whether SonusLibri uses the drive. Greyed out when the server may not open it; a line says why, such as the device not being passed in to the container |
| **Read offset** | The drive's read offset in samples. Shown for a drive that has a name. Empty to forget it |
| **Remove** | For a drive you added by its device path |
| **Look Up Read Offsets** | Asks the AccurateRip list for each drive's offset |
| **A drive's device path** with **Add a Drive** | Adds a drive by its path, such as `/dev/sr1`. Locked until the page has a password |

With no drive, a line says SonusLibri works with audio files only; a drive plugged in later
shows up here.

## AI Models (Mac)

![Settings → AI Models on the Mac, listening with the Whisper Base model](images/mac-settings-ai-models.png)

What listens for chapter headings and for the title, author and reader said at a book's start.
Everything is heard on this Mac; nothing is sent anywhere.

| Setting | What it does |
|---|---|
| **Listen with** | What [Find Chapters](chapters.md#find-chapters), a ripped disc and a book being prepared listen with. **Apple Speech Recognition** (the default) comes with macOS, which fetches each language's model the first time it is heard. A downloaded Whisper model can be chosen instead, listed as **Whisper** and its name |
| **Hears … languages** line | Under **Listen with** and under each model: how many languages it hears, and whether your books' languages are among them. A warning says which aren't, and how many of your books are read in them. **Show All** lists every language, your books' first |
| **Download** | Fetches a Whisper model from whisper.cpp's page on Hugging Face. Nothing is fetched unless you click it. A progress bar shows how far it has got, and **Stop** ends it. A model is listened with as soon as it is here, unless another Whisper model already is |
| **Move to Trash** | Takes a model off this Mac. Apple's recognition is used again if that model was in use. **Download** fetches it again |
| **Show in Finder** | Opens the models folder. A whisper.cpp model (`ggml-….bin`) put there by hand is listed too, to choose or remove |

The models offered. Bigger models hear better and take longer.

| Model | Size | What it is good for |
|---|---|---|
| **Small** | 488 MB | A good start: hears chapter headings well in most languages, at a few times the speed of speech on a plain processor |
| **Base** | 148 MB | Fast and light, for a small or old computer. Misses more words, most of all outside English |
| **Large v3 Turbo (compact)** | 574 MB | Hears nearly as well as the largest model at about the size of Small. Best choice for Finnish and other smaller languages |
| **Medium** | 1.5 GB | Hears better than Small and takes about three times as long |
| **Large v3 Turbo** | 1.6 GB | The best hearing that is still quick; wants 4 GB of memory to spare, or a graphics card |

Whisper is OpenAI's open speech model, heard on this Mac with whisper.cpp, which comes inside
the app.

## Tools (web page)

![Settings → Tools on the web page, here on a computer without whisper.cpp](images/web-settings-tools.png)

The programs the server runs, and the speech models it hears with.

| Setting | What it does |
|---|---|
| **Programs** | **ffmpeg** (reads and writes all audio), **ffprobe** (reads what an audio file holds) and **whisper-cli** (hears chapter headings with a Whisper model on this computer). Each shows its version and where it was found, or "not found" with whether it is needed or optional. whisper-cli is optional. A note says when this ffmpeg has no HE-AAC encoder, so the smallest audiobook sizes aren't offered |
| **Where the programs are** → **ffmpeg**, **ffprobe**, **whisper-cli** | A program's whole path, to use another copy than the one that came with SonusLibri. Empty uses the program's own. A path must be an executable file, or it is refused. Locked until the page has a password |
| **Speech models** | The Whisper models, each with its size and what it is good for. **Download** fetches one (nothing is fetched unless you ask), **Stop** ends a fetch, and **Remove** deletes a model. A line says which folder they are kept in. Bigger models hear better and take longer |

The models offered are **Small** (488 MB), **Base** (148 MB), **Large v3 Turbo (compact)**
(574 MB), **Medium** (1.5 GB) and **Large v3 Turbo** (1.6 GB); see [AI Models](#ai-models-mac)
for what each is good for. A model put in the folder by hand is listed too. The Whisper
card under [Services](#services) says which of them it hears with.

## Access (web page)

Who may use the page.

| Setting | What it does |
|---|---|
| **Who can reach this server** → **Other networks** | The home network always gets in: addresses that begin `192.168`, `10`, or `172.16` to `172.31`, and the server's own computer. Anyone else is turned away, unless their network is added here: an address, like `100.101.4.7`, or a range, like `100.64.0.0/10` (a VPN's). Up to fifty. Locked without a password |
| **Turned away lately** | The addresses the server turned away, newest first, each with when and how many times. **Approve Network** adds one to **Other networks**. Shown when someone was turned away since the server started |
| **Names this page is opened by** → **Other names** | Without a password the page answers only to addresses and to names that can't be public ones (`books.local`, `nas`). A name of your own, like `books.example.org`, is added here. Up to twenty, with letters, digits, dots and hyphens |
| **Password** → **New password** and **The same once more** | With **Set Password** (or **Change Password** when there is one). Other devices have to sign in again |
| **Sign Out** | Signs this browser out. Also at the bottom of the sidebar |
| **Use Without a Password…** | Asks first, then **Remove the Password** or **Keep It**. Anyone on the network could then use the page, and the settings that name programs, folders and servers, or let in other networks, would lock |
| **Other programs** → **Create a Token** | Creates a token for the Mac app (or another program) to use this server's books and CDs, with the server's address shown beside it. The token is shown once, with **Copy**. Needed with or without a password; without one, anyone who can open the page can create a new one |
| **Create a New Token…** | Replaces the token; the program using the old one stops reaching the server until it is given the new one |
| **Take the Token Away** | Ends the token |

A server that answers only the computer it runs on needs no password, and the card says so. A
page opened to the network without a password keeps the settings that name programs, folders
and servers, and **Other networks**, locked, and a password can't be set from it; see
[Installing](../setup-docker.md#adding-a-password-later).
