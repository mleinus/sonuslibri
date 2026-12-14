# Add-ons

Most of what SonusLibri does with the outside world is an add-on, called a **plugin**: each
catalogue, each disc reader and rip check, each server books are sent to, the speech
recognition. The program's own features are written the same way an add-on of yours would
be.

## Using add-ons

A plugin has a switch in the Settings tab it belongs to, with its settings under it while it
is on. Nearly all are on until you turn them off. Servers are the exception: they are added
with **Add Service**, and each has its own switch, **Send each new audiobook here** (on the
web page, the switch in the service's heading).

| Settings tab | Plugins |
|---|---|
| **Metadata** | AudioSilo, Audible, Apple Books, Open Library, Finna, Suomalainen Kirjakauppa |
| **CDs** | Disc Databases, Track Length Check, AccurateRip, CUETools Database. On the Mac, also the macOS CD Reader and Careful CD Reader. On Linux, also the CD Drive |
| **Services** | Audiobookshelf, Plex, Jellyfin, each added with **Add Service** (on the web page also the speech plugins Whisper, Speech Server and Speech Command, whose models are in **Tools**) |
| **Output** (Mac) | **Send to Books** and **Send to Music**, under **After creating** |

On the Mac, the Metadata tab lists its plugins under **Catalogues**, and the CDs tab under
**Reading and checking discs**. The Mac's own speech recognition has no switch.

A plugin that is off is left out everywhere, and its settings are kept for when it is on
again. **Remove Service** takes a server out of Services the same way: it stops sending
there and keeps its address and key.

On the Mac, rest the pointer on a plugin's name to see what it does and what it sends where. On
the web page, open **About this feature** under a plugin to see the same. That text also gives its
version and who made it. The same facts are in [What SonusLibri uses](software.md).

## Writing your own

Plugins are for developers to write: see [Writing your own plugin](../plugins/writing-your-own.md).
