# Installing SonusLibri on Unraid or Docker

SonusLibri for Docker is one container that you use from a web browser. FFmpeg and whisper.cpp
are inside it.

Follow [Unraid](#on-unraid), [plain Docker](#with-docker) or
[Docker Compose](#with-docker-compose), then see the [user guide](guide/README.md).

## What you need

- An Unraid server or another 64-bit Linux computer that runs Docker. The processor can be Intel or
  AMD (from about 2013 or later), or ARM.
- Space for the books you are working on. A disc takes about 50 MB as AAC, or 300 MB as Apple
  Lossless.
- 150 MB to 1.6 GB for a speech model, if you want chapters found by listening.
- A CD or DVD drive in the server, if you want to rip discs there.

Docker Desktop on Windows or a Mac should run the image too, but that hasn't been tried. It has no
direct way to give a container a CD drive. Ripping a disc on an ARM computer hasn't been tried either.

## The folders

You choose where each of these is on your server:

| Inside the container | What goes there | Needed |
|---|---|---|
| `/config` | Settings, the password, logs | yes |
| `/library` | The working library: ripped discs and added files | yes |
| `/audiobooks` | Finished audiobooks: the folder your audiobook server reads | yes |
| `/input` | Audio files to make books from. Can be read-only | no |
| `/models` | Whisper speech models | to find chapters by listening |
| `/dev/sr0` | The CD drive, passed in as a device | to rip CDs |
| port 8080 | The web page | yes |

`PUID` and `PGID` set the account that owns the files SonusLibri makes. On Unraid they are `99`
and `100`. Elsewhere, use what `id -u` and `id -g` print.

## On Unraid

### 1. Add the template

1. Download [`unraid/sonuslibri.xml`](../unraid/sonuslibri.xml).
2. Copy it to `/boot/config/plugins/dockerMan/templates-user/` on the flash drive. Over the
   network, that is `config/plugins/dockerMan/templates-user` in the `flash` share.
3. In Unraid, open **Docker → Add Container** and choose **SonusLibri** under **Template**.

### 2. Fill in the fields

| Field | What to put there |
|---|---|
| **Web page** | `8080`, or another port if 8080 is taken |
| **Settings** | Leave as is |
| **Library** | Leave as is, or a share with more room |
| **Audiobooks** | The share your audiobook server reads, for example `/mnt/user/media/audiobooks` |
| **Audio to add** | A share you drop audio files into, or empty |
| **CD drive** | `/dev/sr0`, or empty without a drive |

**Show more settings** has the speech models folder, `PUID` and `PGID`, the time zone and
**Forgot the password** (leave it empty).

### 3. Start it

Click **Apply**. When the container has started, click its icon and choose **WebUI**.

### 4. The first visit

A short setup opens:

1. **Who may use this page?** Set a password (recommended), or use the page without one. Without
   a password, settings that name programs, folders and servers stay locked, because anyone on
   your network could change them.
2. **Programs**: FFmpeg and whisper.cpp should both be found.
3. **CD drives**: the drive you passed in, or none.
4. **Folders**: each must be writable before you can finish. If one isn't, check its path, `PUID`
   and `PGID`.

## With Docker

Make a folder for SonusLibri, go into it, and run:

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
- Leave out `--device /dev/sr0` without a CD drive.
- Keep `--hostname`. Without a fixed name, a new container can find the library "open in another
  copy" for up to ten minutes after a crash or an update.

Then open `http://localhost:8080` on the same computer and go through
[the first visit](#4-the-first-visit). From another computer, replace
`localhost` with the server's IP address, which `hostname -I` prints on the server.

## With Docker Compose

Copy [`docker-compose.yml`](../docker-compose.yml) into a folder. Change `PUID`, `PGID`, `TZ` and
the `audiobooks` line, and uncomment the `devices` lines if the computer has a CD drive. Then run:

```bash
docker compose up -d
```

Then open `http://localhost:8080`, as [above](#with-docker).

## Checking that it works

- **Settings → Tools** lists FFmpeg and whisper.cpp with their versions.
- **Settings → CDs** lists the CD drives, and says what to do about one it can't use.
- An audio file you put in the **Audio to add** folder shows up under **Add Files**.

## The CD drive

Pass the drive in with `--device /dev/sr0`, or the **CD drive** field on Unraid. Run
`ls /dev/sr*` on the server if the drive has another name.

If **Settings → CDs** says the drive can't be opened:

- **Not passed in**: add the device and start the container again.
- **Not allowed**: the account in `PUID` may not open the drive. Check that the drive's group
  (`ls -l /dev/sr0`) can read it. On Unraid, `99` and `100` work.

## Speech models

Finding chapters by listening needs a Whisper model. Download one in **Settings → Tools → Speech
models**. Start with **Large v3 Turbo (compact)** for Finnish and other smaller languages, or
**Small** for English on a modest computer. All of them are in
[Whisper models](guide/chapters.md#whisper-models).

You can also put a model file (`ggml-….bin`) in `/models` yourself.

## Sharing with a Mac

The Mac app can import CDs with the server's drive, and the server can find chapters with the Mac's
speech recognition, which is much faster than Whisper without a graphics card. Each side chooses what
it shares. Nothing is shared until you turn it on.

1. On the server's page, open **Settings → Access → Other programs**, click **Create a Token** and
   copy it. It is shown once.
2. In the Mac app, open **Settings → Services → SonusLibri Server**. Enter the server's address
   (`http://server:8080`) and the token.
3. Turn on what you want to use:

| To | On the server, in Settings → Access | On the Mac, in Settings → Services |
|---|---|---|
| Import CDs on the Mac with the server's drive | **Share with other programs → CD drive** | **Use from the Server → CD Drive** (on at first) |
| Find the server's chapters on the Mac | **Use from your Mac → Listening** | **Share with the Server → Listening** |

The Mac connects to the server, so the server needs no address for the Mac. SonusLibri has to be open
on the Mac. See [A drive on another computer](guide/cds.md#a-drive-on-another-computer-mac) and
[Listening on your Mac](guide/chapters.md#listening-on-your-mac-web-page).

The token lets a program use the server's books and what the server shares, but not change its
settings or password. It ends when you create a new one, change or remove the password, or choose
**Take the Token Away**. Outside the home network, the Mac sends it only over `https`.

## Who can reach the server

The server answers only your home network: addresses that begin `192.168`, `10`, or `172.16` to
`172.31`, and IPv6's local addresses. To let in another network, such as a VPN, set a password and
add the address or range (like `100.64.0.0/10`) in **Settings → Access → Other networks**. Or
click **Approve Network** beside an address under **Turned away lately**.

**Set a password if the port can be reached from outside your home.** Some Docker setups (rootless
Docker, Docker Desktop, IPv6 turned into IPv4) make every visitor look like one at home. Then only
the password keeps strangers out.

## A forgotten password

Start the container once with `-e RESET_PASSWORD=1` (on Unraid, put `1` in **Forgot the
password**). Open the page, choose again, and take the variable away.

With the container running, this does the same:

```bash
docker exec sonuslibri sonuslibri reset-password
```

## Adding a password later

You can't set a password from a page that has none, because anyone on the network could. Reset it
as for a forgotten password. The page then asks again how it is protected.

## Behind a reverse proxy (HTTPS)

Use a reverse proxy, such as Nginx Proxy Manager or SWAG, to reach the page from outside your home
or to get [browser notifications](guide/settings.md#notifications), which need `https://`.

- Pass the `Host` header through unchanged.
- Set a password. Every request counts as coming from the proxy, so when the proxy is on your home
  network, [the home network rule](#who-can-reach-the-server) doesn't keep visitors out.
- Wrong passwords are also counted by the proxy's address, so one person's mistakes can make
  everyone wait a minute.

## Updating

The page says when there is a newer version, at the bottom of the sidebar.

On Unraid, choose **Docker → Check for Updates**, then **apply update**.

With Docker Compose, run this in the folder of your `docker-compose.yml`:

```bash
docker compose pull && docker compose up -d
```

With Docker alone, run:

```bash
docker pull ghcr.io/mleinus/sonuslibri:edge
```

Then remove the old container and start it again with the same command.

Your settings, library and models stay in their folders. A disc that was being ripped goes on
where it stopped.

## HE-AAC

The image's FFmpeg can't make HE-AAC, so a book set to one of the "Smaller Files" qualities is
made as AAC at twice the bit rate. To get HE-AAC, build the image with an FFmpeg that has
`libfdk_aac`. `FFMPEG_IMAGE` names an image with `ffmpeg` and `ffprobe` in `/usr/local/bin`:

```bash
docker build --build-arg FFMPEG_IMAGE=your_ffmpeg_image -t sonuslibri .
```

## Building the image yourself

From a copy of the repository:

```bash
docker build -t sonuslibri .
```

Use `sonuslibri` in place of `ghcr.io/mleinus/sonuslibri:edge` in the commands above, or in the
Unraid template's **Repository** field.

To try a build on throwaway folders:

```bash
RUNNER=docker tools/try-image.sh sonuslibri
```

On a Mac with Apple's `container` tool, use `make image` and `make try-image`.
