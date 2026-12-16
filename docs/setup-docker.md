# Installing SonusLibri on Unraid or Docker

SonusLibri for Docker is one container. Inside it are the program, FFmpeg (for reading
and making audio) and whisper.cpp (for hearing chapter headings). You use it from a web
browser on any computer in your home. A CD drive in the server is optional.

This page takes you through it step by step: [Unraid](#on-unraid) first, then
[plain Docker](#with-docker) and [Docker Compose](#with-docker-compose). What to do once it
runs is in the [user guide](guide/README.md).

## What you need

- A computer that runs Docker: an Unraid server, or any Linux computer.
  The image is made for Intel/AMD (x86-64) processors, from about 2013 on.
  Docker Desktop on Windows or an Intel Mac should run it too, but that hasn't been tried,
  and it has no direct way to give the container a CD drive.
- Space for the working library: a ripped disc takes about 50 MB as AAC, or about 300 MB as
  Apple Lossless, until its book is made. A Whisper speech model takes 150 MB to 1.6 GB.
- A shared folder your audiobook server (such as Audiobookshelf) reads, for the finished books.
- A CD or DVD drive in the server, if you want to rip discs there.

## The folders

Every installation has the same folders inside the container. You choose where each one is
on your server.

| Inside the container | What goes there | Needed |
|---|---|---|
| `/config` | Settings, the password, logs | yes |
| `/library` | The working library: ripped discs and added files, until a book is made | yes |
| `/audiobooks` | Finished audiobooks: the folder your audiobook server reads | yes |
| `/input` | Audio files to make books from. Read-only is fine: nothing in it is changed | no |
| `/models` | Whisper speech models, fetched in Settings | if you want chapters found by listening |
| `/dev/sr0` | The CD drive, passed in as a device | if you rip CDs |
| port 8080 | The web page | yes |

`PUID` and `PGID` tell the container which account to make files as, so the books belong to
you and not to `root`. On Unraid they are `99` and `100`. Elsewhere, run `id -u` and `id -g`
on the server and use what they print.

## On Unraid

### 1. Add the template

1. Download [`unraid/sonuslibri.xml`](../unraid/sonuslibri.xml) from the repository.
2. Copy it onto the server's flash drive, into
   `/boot/config/plugins/dockerMan/templates-user/`. Over the network that is the `flash`
   share, folder `config/plugins/dockerMan/templates-user`.
3. In Unraid, open **Docker** → **Add Container**. Under **Template**, choose
   **SonusLibri**.

The template fills in everything with sensible values. You only need to look at the next
step's fields.

### 2. Fill in the fields

| Field | What to put there |
|---|---|
| **Web page** | `8080`, or another port if 8080 is taken on your server |
| **Settings** | Leave as is (`/mnt/user/appdata/sonuslibri`) |
| **Library** | Leave as is, or a share with room for the discs you are working on |
| **Audiobooks** | The share your audiobook server reads, for example `/mnt/user/media/audiobooks` |
| **Audio to add** | A share you drop audio files into, or empty |
| **CD drive** | `/dev/sr0` if the server has a drive. Empty it if not |

Under **Show more settings** are the speech models folder, `PUID`/`PGID` (`99`/`100`), the
time zone, and **Forgot the password** (leave empty).

### 3. Start it

Click **Apply**. Unraid downloads the image and starts the container. When it
shows as started, click its icon and choose **WebUI**.

### 4. The first visit

The page opens with a short setup, one screen at a time:

1. **Who may use this page?** Set a password (recommended): anyone opening the page signs
   in with it. Or use it without one, if only people you trust are on your network; settings
   that name programs, folders and servers then stay locked, because anyone on the network
   could change them.
2. **Programs**: FFmpeg and whisper.cpp, found inside the image.
3. **CD drives**: the drive passed in, or none.
4. **Folders**: each folder above, and whether SonusLibri can write to it. Setup can't be
   finished while a folder it must write to can't be written: check the path, and `PUID` and
   `PGID`.

Then the library opens. Continue with [the user guide](guide/README.md).

## With Docker

On any Linux computer with Docker. Make a folder for SonusLibri, go into it, and run:

```bash
docker run -d --name sonuslibri --hostname sonuslibri -p 8080:8080 \
  -e PUID=$(id -u) -e PGID=$(id -g) -e TZ=Etc/UTC \
  -v ./config:/config -v ./library:/library -v ./audiobooks:/audiobooks \
  -v ./models:/models -v ./input:/input:ro \
  --device /dev/sr0 \
  ghcr.io/mleinus/sonuslibri:edge
```

- Change `TZ` to your time zone.
- Point `./audiobooks` at the folder your audiobook server reads, for example
  `-v /srv/media/audiobooks:/audiobooks`.
- Leave out `--device /dev/sr0` on a computer without a CD drive.

Then open `http://<the computer's name or address>:8080` and go through
[the first visit](#4-the-first-visit).

`--hostname sonuslibri` gives the container the same name each time it is made. The program
marks the library as in use under that name and knows its own mark again after a crash or a
power cut. Without it, a new container may find the library "open in another copy" for up to
ten minutes.

## With Docker Compose

[`docker-compose.yml`](../docker-compose.yml) in the repository says the same as the command
above. Copy it into a folder, change the `PUID`, `PGID`, `TZ` and the `audiobooks` line, take
the `#` off the `devices` lines if the computer has a CD drive, and run:

```bash
docker compose up -d
```

## Checking that it works

- **Settings → Tools** lists the programs inside (FFmpeg with its version, and whisper.cpp)
  and says when one is missing.
- **Settings → CDs** lists the CD drives. A drive the server has but the container wasn't
  given, or one it may not open, is shown with what to do.
- Put an audio file in the **Audio to add** folder, then **Add Files** in the page: it should
  appear as a book.

## The CD drive

The drive is passed in as a device (`--device /dev/sr0`, or the **CD drive** field on
Unraid). The program joins the group that owns it by itself. If **Settings → CDs** says the
drive can't be opened:

- **Not passed in**: the server has the drive but the container wasn't given it. Add the
  device and start the container again.
- **Not allowed**: the account in `PUID` may not open it. On Unraid this doesn't happen with
  `99`/`100`; elsewhere, check that the drive's group (`ls -l /dev/sr0`) can read it.

Run `ls /dev/sr*` on the server to see what the drive is called if it isn't `sr0`.

## Speech models

Finding chapters by listening needs a Whisper model. **Settings → Tools → Speech models**
lists them with their sizes and what each is good for, and downloads the one you choose into
`/models`. A model file you put there yourself (`ggml-….bin`) is found too. Start with
**Large v3 Turbo (compact)** for Finnish and other smaller languages, or **Small** for
English on a modest computer. Nothing is downloaded unless you ask.

## Using the server's CD drive from a Mac

A Mac without a CD drive can use the server's. In the Mac app, open **Settings → CDs** and,
under **A CD Drive on Another Computer**, enter the server's address (`http://server:8080`).
**Import CD** then offers the server's drive beside the Mac's own.

**Rip discs to** chooses where the book ends up:

- **The server**: the book is made in the server's library, as if ripped there.
- **This Mac**: the disc is ripped in the server's drive, then the book comes over into the
  Mac's library, disc by disc. Once every disc is in, it is taken off the server.

The Mac needs a token too, with or without a password: in the server's page, **Settings →
Access → Other programs → Create a Token**, and paste it into the Mac's Settings. The token is
shown once and kept in the Mac's Keychain. It lets a program use the server's books and CDs,
but not change its settings, plugins, password or setup. **Create a New Token…**, a new
password, choosing no password, or **Take the Token Away** ends it. Without a password,
anyone who can open the page can create a new token, and the old one then stops working.
The Mac won't send a token over plain `http` to an address outside the home network: use
`https` there.

## Who can reach the server

The server answers only its home network: addresses that begin `192.168`, `10`, or `172.16`
to `172.31`, IPv6's local addresses, and the server's own computer. Anyone else is turned
away. To let in another network, such as a VPN's, add its address or range (like
`100.64.0.0/10`) in **Settings → Access → Who can reach this server → Other networks**. The
same card lists who was **Turned away lately**, with **Approve Network** beside each address.
Both need a password on the page: without one, anyone at home could let others in. Networks
added before stay let in.

**Set a password if the server's port can be reached from outside your home.** The server
goes by the address a request comes from, and some Docker setups (rootless Docker, Docker
Desktop, IPv6 turned into IPv4 by Docker) hand every request on from Docker's own address,
which is a home one. A visitor from outside then looks like one at home, and only the password
keeps them out.

The page itself gets in by being opened, and only other programs need the token. Over plain
`http` a browser doesn't mark which requests come from the page, so the page is given its
own pass when it opens: a session cookie, as after signing in.

## A forgotten password

Start the container once with `-e RESET_PASSWORD=1` (on Unraid: put `1` in **Forgot the
password**), open the page and choose again, then take the variable away. Or, with the
container running:

```bash
docker exec sonuslibri sonuslibri reset-password
```

## Adding a password later

A page set up without a password can't be given one from the page itself: anyone on the
network could do that, and whoever did would hold the settings a password protects. Reset
the choice the same way as a forgotten password, then open the page: it asks again how it
is protected.

## Behind a reverse proxy (HTTPS)

To reach the page from outside your home, or to have the browser show
[notifications](guide/settings.md#notifications) (browsers allow them only on `https://`
pages), put SonusLibri behind a reverse proxy such as Nginx Proxy Manager or SWAG. Have the
proxy pass the `Host` header through unchanged, and set a password: the page checks that a
request comes from the address it was opened at, and wrong passwords are counted by the
address they come from, which behind a proxy is the proxy's for everyone. For the same
reason, every request through the proxy counts as coming from the home network when the proxy
is on it: [Who can reach the server](#who-can-reach-the-server) then keeps out only those who
reach the server's port directly.

## Updating

On Unraid: **Docker** → **Check for Updates**, then **apply update**. With Docker:

```bash
docker pull ghcr.io/mleinus/sonuslibri:edge
```

Then remove the old container and start it again with the same command (or
`docker compose up -d`). FFmpeg and whisper.cpp come with the image and are updated with it.
Your settings, library and models are in the folders above and stay. A disc being ripped when
the container stops keeps what is ripped and goes on when the container is back and the disc
is in.

## HE-AAC

The image's FFmpeg (Debian's) can't make HE-AAC, so the two "Smaller Files" qualities aren't
offered, and a book already set to HE-AAC (a library brought from the Mac) is made as AAC at
twice the bit rate; the page says so. For HE-AAC, build the image with an FFmpeg that has
`libfdk_aac`:

```bash
docker build --build-arg FFMPEG_IMAGE=<an image with ffmpeg and ffprobe in /usr/local/bin> -t sonuslibri .
```

## Building the image yourself

From a copy of the repository:

```bash
docker build -t sonuslibri .
```

Use `sonuslibri` in place of `ghcr.io/mleinus/sonuslibri:edge` in the commands above (on
Unraid, in the template's **Repository** field). To try a build on throwaway folders, the way
a person would use it through the API:

```bash
RUNNER=docker tools/try-image.sh sonuslibri
```

On a Mac with Apple's `container` tool: `make image` and `make try-image`.
