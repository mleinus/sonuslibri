# Settings

On the Mac, choose **SonusLibri → Settings…** (⌘,). On the web page, **Settings** is at the bottom of
the sidebar. Changes take effect at once.

On the web page, settings that name programs, folders or servers are locked until you
[set a password](#access-web-page), because anyone on your network could change them.

## General

![Settings → General on the Mac](images/mac-settings-general.png)

| Setting | What it does |
|---|---|
| **Library folder** (Mac) | Where the library is, `~/Music/SonusLibri` at first |
| **Name added files by** | Names chapters by the files' title tags (at first) or file names |
| **Split added files at their own chapter marks** | Makes a chapter of each mark in files such as `.m4b`. On at first |
| **Write the author as**, **Write the narrator as** | The tags that hold them in the made file: **Artist** and **Album Artist** at first. Change them if your player shows them wrongly |
| **Name one-file-per-chapter files by** | The chapter's name (at first), or the book's title and a number |
| **Scale covers and chapter pictures down to** | The largest size pictures are kept at, 1500 × 1500 at first |
| **Behind chapter pictures** | The colour around pictures that aren't square |
| **What it was made from** | What happens to a book's audio [after the audiobook is made](making-audiobooks.md#after-an-audiobook-is-made) |
| **Send new audiobooks to a server** (Mac) | The same switches as in [Services](#services) |
| **Once it is sent** (Mac) or **Once it is sent to a server** (web page) | Keeps the book (at first), or removes the book and its files once every server has it |
| **Check for a new version once a day** | Shows [a notice in the sidebar](library.md#the-update-notice) when there is one. Nothing about you or your books is sent. On at first |

## Output

| Mac | Web page |
|---|---|
| ![Settings → Output on the Mac](images/mac-settings-output.png) | ![Settings → Output on the web page](images/web-settings-output.png) |

| Setting | What it does |
|---|---|
| **Audiobooks go to** (Mac) | A folder (your Desktop at first), or **Ask Each Time** |
| **Put each book in folders of its own** | Off, all files go straight into the audiobooks folder. On at first |
| **Folders**, **File names** | Patterns for the names. An example shows the result. See [Where audiobooks are made](making-audiobooks.md#where-audiobooks-are-made) |
| **Level the volume of new books** | [Evens out the loudness](making-audiobooks.md#level-the-volume) between discs. Off at first |
| **Send to Books** (Mac) | Adds each audiobook to the Books app. On at first |

On the web page, the **Folders** card lists the folders the server uses and says when one can't be
written to.

## Services

![Settings → Services on the Mac](images/mac-settings-services.png)

**Add Service** adds a server to [send audiobooks to](making-audiobooks.md#send-to-server).

| Setting | What it does |
|---|---|
| **Send books by** | **Uploading them** needs only the address and token. **Copying them into its folder** needs the server's library folder open on this computer |
| **Address** | The address you open the server at in a browser |
| **API token** | A key made in the server. It is never shown again, only replaced or removed |
| **Library** | The Audiobookshelf library uploads go to. **Check Connection** lists them |
| **Library folder** | The folder the server reads, for copying |
| **Check Connection** | Tests the address, token and folder |
| **Send each new audiobook here** | Sends new audiobooks by themselves |
| **Remove Service** | Stops sending there. The address and token are kept |

The server's [icon in the toolbar](library.md#service-icons) shows whether it is there.

### SonusLibri server (Mac)

Connects this Mac to [SonusLibri in Docker](../setup-docker.md#sharing-with-a-mac) on another computer.

| Setting | What it does |
|---|---|
| **Address** | The server's address, such as `server:8080` |
| **Token** | Created on the server's page, in **Settings → Access** |
| **Check Connection** | Tests the address and token |
| **Share with the Server** → **Listening** | Lets the server [find chapters on this Mac](chapters.md#listening-on-your-mac-web-page). Off at first |
| **Use from the Server** → **CD Drive** | Offers [the server's drive](cds.md#a-drive-on-another-computer-mac) in Import CD. Says whether it is available, in use or not shared |
| **Rip discs to** | **This Mac**, or the server's library |

### Speech plugins (web page)

On the web page, Services also has the plugins that hear speech. The first one that is on and ready is
used:

| Setting | What it does |
|---|---|
| **Whisper** → **Models folder** | Where the model files are, `/models` in Docker |
| **Whisper** → **Model** | Which downloaded model it uses |
| **Whisper** → **Processor threads** | 4 at first. More is faster, up to the number of cores |
| **Speech Server** | A transcription server of your own, by its address and model name. It is sent the sound of the book |
| **Speech Command** | A program of your own that writes subtitles (SRT). See [Speech](../plugins/speech.md#speech-command) |

## Notifications

| Mac | Web page |
|---|---|
| ![Settings → Notifications on the Mac](images/mac-settings-notifications.png) | ![Settings → Notifications on the web page](images/web-settings-notifications.png) |

Choose which finished work shows a notification, and the sounds for a made audiobook and for added discs
and files. Notifications show only while you are looking at something else.

On the Mac, macOS asks once whether SonusLibri may show notifications. Your own short sounds in
`~/Library/Sounds` are listed too.

On the web page, click **Allow Notifications…** once in each browser. Browsers allow notifications only on
`https://` pages and on the server's own computer: see
[Behind a reverse proxy](../setup-docker.md#behind-a-reverse-proxy-https). Sounds play only after you have
clicked in the page.

## Metadata

![Settings → Metadata on the Mac](images/mac-settings-metadata.png)

| Setting | What it does |
|---|---|
| The catalogues | A switch for each. See [The catalogues](metadata.md#the-catalogues) |
| **Audible store** | Which country's Audible is searched |
| **Fill empty details from the files' own tags** | [Takes details from added files](metadata.md#details-from-the-files). On at first |
| **Prepare added books automatically** | [Analyses added books](adding-and-reviewing.md#how-added-books-are-prepared) in the background. On at first |
| **Listen only after long pauses** | Listens at the start of each file and after pauses of 2 seconds or more, which is much faster. Turn it off if headings are missed. On at first |
| **Detect the title, author and reader from the start of a book** | Offers what the reader says there in Review. On at first |
| **Also look the book up in the catalogues** | Looks up the title heard. Needs the switch above. On at first |
| **Take each detail from** | The catalogue to prefer for each detail in Fetch Metadata |

## CDs

![Settings → CDs on the Mac](images/mac-settings-cds.png)

| Setting | What it does |
|---|---|
| **Rip as Apple Lossless (an exact copy of the disc)** | Instead of AAC; several times as large. Off at first |
| **Eject each CD when it's imported** | On at first |
| **Import the next disc of a set as soon as it's inserted** | [Rips the discs of a set](cds.md#discs-of-a-set) without Import CD. On at first |
| **Analyse each audiobook disc for chapters once it's ripped** | Has the chapters ready when the set is in. On at first |
| **Read discs with** (Mac) | **macOS CD Reader** is fast. **Careful CD Reader** is for worn discs: see [Careful reading](cds.md#careful-reading) |
| **Read a spot that differs up to** | How many more times careful reading tries: 2 to 40, 10 at first |
| **Read a track only once when AccurateRip confirms it** | Saves time on discs AccurateRip knows. On at first |
| **Read tracks the macOS reader gets wrong again, carefully** (Mac) | Repairs doubtful tracks before the disc comes out. On at first |
| **Disc Databases** → **Lookup services** | The databases that name a disc, asked from the top until one knows it: MusicBrainz, freedb and gnudb at first |
| **Track Length Check**, **AccurateRip**, **CUETools Database** | The [rip checks](cds.md#what-the-checks-tell-you) |
| **Look up drives' read offsets on accuraterip.com** | Finds the correction AccurateRip needs for your drive. On at first |
| **Drive read offsets** | The correction for each drive, in samples. Type it yourself if AccurateRip doesn't list the drive |
| **Repair read errors from the database** | Mends small errors with the CUETools database's data. On at first |

Some CDDB servers, such as gnudb, answer only when the greeting has an email address. Type it as the
service's greeting. It is sent to that server only.

### Drive Watcher (Mac)

**Start Drive Watcher** closes the window and [rips every CD you insert](cds.md#the-drive-watcher-mac).

### CD drives (web page)

Switch each of the server's drives on or off, and set its read offset. **Add a Drive** adds one by its
path, such as `/dev/sr1`.

## AI Models (Mac)

![Settings → AI Models on the Mac, listening with the Whisper Base model](images/mac-settings-ai-models.png)

Chooses what listens for chapter headings. Nothing leaves this Mac.

| Setting | What it does |
|---|---|
| **Listen with** | **Apple Speech Recognition** (at first), or a Whisper model you downloaded |
| **Hears … languages** | Says whether the model knows the languages of your books |
| **Download** | Fetches a [Whisper model](chapters.md#whisper-models) from Hugging Face |
| **Move to Trash** | Removes a model |
| **Show in Finder** | Opens the models folder. You can put a `ggml-….bin` file there yourself |

## Tools (web page)

![Settings → Tools on the web page, here on a computer without whisper.cpp](images/web-settings-tools.png)

| Setting | What it does |
|---|---|
| **Programs** | Shows ffmpeg, ffprobe and whisper-cli, with their versions |
| **Where the programs are** | The full path of another copy to use instead |
| **Speech models** | Downloads and removes [Whisper models](chapters.md#whisper-models) |

## Access (web page)

| Setting | What it does |
|---|---|
| **Other networks** | Addresses or ranges outside your home that may use the server, such as `100.64.0.0/10` for a VPN. Needs a password |
| **Turned away lately** | Addresses the server refused. **Approve Network** lets one in |
| **Other names** | Names of your own the page is opened by, such as `books.example.org`. Needed only without a password |
| **Set Password**, **Change Password** | Other devices have to sign in again |
| **Use Without a Password…** | Anyone on your network can then use the page |
| **Create a Token** | Lets the Mac app or another program use this server's books and what it shares. The token is shown once |
| **Create a New Token…** | Replaces the token. The old one stops working |
| **Take the Token Away** | Ends the token |
| **Share with other programs** → **CD drive** | Lets a program with the token import CDs in this server's drive. Off for a new token |
| **Use from your Mac** → **Listening** | [Finds chapters on a Mac](chapters.md#listening-on-your-mac-web-page) that shares its listening |
| **When the Mac is away** | Listens here with the server's own speech model, or waits for the Mac |

A password can't be set from a page that has none: see
[Adding a password later](../setup-docker.md#adding-a-password-later).
