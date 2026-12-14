#!/bin/sh
# Starts SonusLibri as the account PUID:PGID names (so what it makes belongs to the person,
# not to root), in the groups that own the CD drives passed in.
set -e

if [ "$(id -u)" != 0 ]; then
    # Started as an account of the person's choosing (docker run --user): nothing to set up.
    exec "$@"
fi

PUID="${PUID:-99}"
PGID="${PGID:-100}"
case "$PUID$PGID" in
    *[!0-9]*) echo "PUID and PGID have to be numbers (got PUID=$PUID PGID=$PGID)." >&2; exit 64 ;;
esac

if ! getent group "$PGID" >/dev/null; then groupadd -g "$PGID" sonuslibri; fi
if id sonuslibri >/dev/null 2>&1; then
    usermod -o -u "$PUID" -g "$PGID" sonuslibri
else
    useradd -o -u "$PUID" -g "$PGID" -M -d /config -s /usr/sbin/nologin sonuslibri
fi

# A drive passed in (--device /dev/sr0) keeps the group it has on the host, by number.
for drive in /dev/sr* /dev/sg* /dev/cdrom*; do
    [ -e "$drive" ] || continue
    gid="$(stat -c %g "$drive")"
    [ "$gid" != 0 ] || continue
    group="$(getent group "$gid" | cut -d: -f1)"
    if [ -z "$group" ]; then
        group="drive$gid"
        groupadd -g "$gid" "$group"
    fi
    usermod -aG "$group" sonuslibri
done

# The program's own folders are its account's; the person's folders are left as they are.
for folder in /config /models; do
    if [ "$(stat -c %u "$folder")" != "$PUID" ]; then chown "$PUID:$PGID" "$folder" 2>/dev/null || true; fi
done
for folder in /library /audiobooks /music; do
    # Only a folder nothing was put over (Docker's own: root's and empty) is handed over.
    if [ "$(stat -c %u "$folder")" = 0 ] && [ -z "$(ls -A "$folder" 2>/dev/null)" ]; then
        chown "$PUID:$PGID" "$folder" 2>/dev/null || true
    fi
done

exec gosu sonuslibri "$@"
