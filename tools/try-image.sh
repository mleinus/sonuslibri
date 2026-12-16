#!/bin/bash
# Tries the image as a person would use it, through the page's own API: the page is protected
# with a password, a folder of audio in /input is added and made into an audiobook, and the
# .m4b turns up in /audiobooks owned by the account PUID names. A second book, set to HE-AAC,
# is made as whatever the image's FFmpeg can (AAC, with a note, when it has no libfdk_aac).
#
#   tools/try-image.sh [image] [port]
#
# Runs the image with Apple's `container`, or with Docker when RUNNER=docker. Needs curl and
# python3 here; the audio is made inside the container, with its own FFmpeg.
set -euo pipefail

image="${1:-sonuslibri:dev}"
port="${2:-18080}"
runner="${RUNNER:-container}"
name="sonuslibri-try-$$"
puid="${TRY_PUID:-1234}"
pgid="${TRY_PGID:-1234}"
base="http://localhost:$port"
work="$(mktemp -d "${TMPDIR:-/tmp}/sonuslibri-try.XXXXXX")"
jar="$work/cookies"
mkdir -p "$work/config" "$work/library" "$work/audiobooks" "$work/music" "$work/models" "$work/input"

finish() {
    status=$?
    if [ "$status" != 0 ]; then
        echo "--- the container's log ---"
        "$runner" logs "$name" 2>&1 | tail -40 || true
    fi
    "$runner" stop "$name" >/dev/null 2>&1 || true
    "$runner" rm "$name" >/dev/null 2>&1 || true
    # What the container made as root in /input can't always be removed by the one running this.
    if [ -n "$work" ] && [ -d "$work" ]; then rm -rf -- "$work" 2>/dev/null || true; fi
    exit "$status"
}
trap finish EXIT

say() { printf '%s\n' "$*"; }
fail() { say "FAILED: $*"; exit 1; }
# json <python expression over `d`>: reads JSON on stdin, prints the expression. The
# expressions are this script's own; the only things put into them are the titles above and
# book ids, which are checked to be ids first.
json() { python3 -c 'import json,sys; d=json.load(sys.stdin); print(eval(sys.argv[1]))' "$1"; }
get() { curl -fsS -b "$jar" "$base$1"; }
nothing='{}'
post() { curl -fsS -b "$jar" -c "$jar" -H 'Content-Type: application/json' -d "${2:-$nothing}" "$base$1"; }
inside() { "$runner" exec "$name" "$@"; }

say "Starting $image as $name on port $port"
"$runner" run -d --name "$name" -p "$port:8080" -e "PUID=$puid" -e "PGID=$pgid" \
    -v "$work/config:/config" -v "$work/library:/library" -v "$work/audiobooks:/audiobooks" \
    -v "$work/music:/music" -v "$work/models:/models" -v "$work/input:/input" "$image" >/dev/null

# Apple's `container` gives each container an address of its own on the Mac, which is surer
# than its published ports; Docker's is reached at the published port.
if [ "$runner" = container ]; then
    for _ in $(seq 1 30); do
        address="$("$runner" list 2>/dev/null | grep -F "$name" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+' | head -1 || true)"
        if [ -n "$address" ]; then base="http://$address:8080"; break; fi
        sleep 1
    done
fi
for _ in $(seq 1 60); do
    if curl -fsS "$base/api/about" >/dev/null 2>&1; then break; fi
    sleep 1
done
about="$(curl -fsS "$base/api/about")" || fail "the page doesn't answer"
[ "$(json 'd["name"]' <<<"$about")" = "SonusLibri" ] || fail "/api/about says $about"
[ "$(json 'd["access"]' <<<"$about")" = "undecided" ] || fail "a new server on the network should wait for the access choice: $about"
say "  answers: $(json 'd["name"] + " " + d["version"] + " on " + d["system"]' <<<"$about")"

# Until the page is protected one way or the other, nothing but setup answers.
code="$(curl -s -o /dev/null -w '%{http_code}' "$base/api/state")"
[ "$code" = 403 ] || fail "the library answered ($code) before the access choice"
password="try-$(date +%s)-$RANDOM-pitkä"
post /api/setup/access "{\"choice\":\"password\",\"password\":\"$password\"}" >/dev/null
code="$(curl -s -o /dev/null -w '%{http_code}' "$base/api/state")"
[ "$code" = 401 ] || fail "the library answered ($code) without signing in"
get /api/state >/dev/null || fail "the session that set the password isn't signed in"
post /api/setup/done >/dev/null
say "  protected with a password; signed in"

# The programs the image carries.
tools="$(get /api/tools)"
for tool in 0 1 2; do
    [ "$(json "d['tools'][$tool]['path'] is not None" <<<"$tools")" = True ] || fail "a program is missing: $(json "d['tools'][$tool]" <<<"$tools")"
done
he="$(json 'd["makesHEAAC"]' <<<"$tools")"
say "  ffmpeg $(json 'd["tools"][0]["version"]' <<<"$tools"); whisper-cli at $(json 'd["tools"][2]["path"]' <<<"$tools"); HE-AAC encoder: $he"
inside sonuslibri tools --config /config >/dev/null || fail "sonuslibri tools fails inside the image"
inside bash -c 'exec 3<>/dev/tcp/127.0.0.1/8080 && printf "GET /api/about HTTP/1.0\r\nHost: localhost\r\n\r\n" >&3 && head -1 <&3 | grep -q " 200 "' \
    || fail "the health check's own command fails"

# A folder of audio, made with the image's FFmpeg, as someone would drop one into /input.
make_book() { # folder, album
    inside mkdir -p "/input/$1"
    for track in 1 2; do
        inside ffmpeg -v error -y -f lavfi -i "sine=frequency=$((330 * track)):duration=3" -ac 1 -b:a 96k \
            -metadata "album=$2" -metadata "artist=Koe Kirjoittaja" -metadata "title=Luku $track" "/input/$1/0$track.mp3"
    done
}
make_book koekirja "Koekirja"
make_book pienikirja "Pieni Kirja"
[ "$(get /api/sources | json 'len(d["sources"])')" = 1 ] || fail "/input isn't offered as a source"

book_id() { get /api/state | json "next((b['id'] for b in d['library']['books'] if b['title'] == '$1' and b['chapters'] == 2), '')"; }
add() { # folder, title -> id
    post /api/add "{\"source\":0,\"paths\":[\"$1\"],\"into\":\"new\"}" >/dev/null
    for _ in $(seq 1 60); do
        id="$(book_id "$2")"
        if [[ "$id" =~ ^[0-9A-Fa-f-]{36}$ ]]; then echo "$id"; return; fi
        sleep 0.5
    done
    fail "“$2” didn't become a book of two chapters: $(get /api/state | json 'd["library"]["books"]')"
}
wait_made() { # id
    for _ in $(seq 1 120); do
        state="$(get /api/state)"
        if [ "$(json "next((b['created'] for b in d['library']['books'] if b['id'] == '$1'), '')" <<<"$state")" = upToDate ]; then return; fi
        alert="$(json 'd["alert"]["message"] if d.get("alert") else ""' <<<"$state")"
        [ -z "$alert" ] || fail "making the book stopped: $alert"
        sleep 0.5
    done
    fail "the book wasn't made in a minute"
}

first="$(add koekirja "Koekirja")"
say "  added /input/koekirja as book $first"
post /api/create "{\"books\":[\"$first\"]}" >/dev/null
wait_made "$first"
made="$(inside find /audiobooks -name 'Koekirja*.m4b' | head -1)"
[ -n "$made" ] || fail "no .m4b in /audiobooks: $(inside find /audiobooks)"
owner="$(inside stat -c '%u:%g' "$made")"
probe="$(inside sonuslibri probe "$made" --config /config)"
seconds="$(json 'round(d["seconds"])' <<<"$probe")"
chapters="$(json 'len(d["chapters"])' <<<"$probe")"
[ "$seconds" = 6 ] && [ "$chapters" = 2 ] || fail "the book is $seconds s with $chapters chapters, not 6 s with 2: $probe"
[ "$(json 'd["album"]' <<<"$probe")" = "Koekirja" ] || fail "the book's title tag is wrong: $probe"
say "  made $made: $seconds s, $chapters chapters, format $(json 'd["format"]' <<<"$probe"), owner $owner"
# Apple's `container` shares the Mac's folders through a layer that shows every file as the
# Mac's own account, so who owns it can be seen only where the folders are Linux's own.
if [ "$runner" = docker ]; then
    [ "$owner" = "$puid:$pgid" ] || fail "the book belongs to $owner, not to PUID:PGID $puid:$pgid"
fi
running_as="$(inside sh -c 'stat -c %u /proc/1')"
[ "$running_as" = "$puid" ] || fail "the program runs as user $running_as, not as PUID $puid"

# A book set to HE-AAC: made as that where there is an encoder for it, else as AAC, and said so.
second="$(add pienikirja "Pieni Kirja")"
post "/api/books/$second/options" '{"audio":{"preset":"mono-small","encoder":"he-aac","dataRate":32000,"channels":1,"sampleRate":44100,"passthrough":false}}' >/dev/null
note="$(get "/api/books/$second" | json 'd.get("audioNote") or ""')"
notes="$(post /api/create "{\"books\":[\"$second\"]}" | json 'len(d["notes"])')"
wait_made "$second"
small="$(inside find /audiobooks -name 'Pieni Kirja*.m4b' | head -1)"
[ -n "$small" ] || fail "the HE-AAC book wasn't made"
format="$(inside sonuslibri probe "$small" --config /config | json 'd["format"]')"
if [ "$he" = True ]; then
    [ -z "$note" ] && [ "$notes" = 0 ] && [ "$format" != aac ] || fail "with an HE-AAC encoder the book should be HE-AAC without a note: $format, “$note”"
else
    [ -n "$note" ] && [ "$notes" = 1 ] && [ "$format" = aac ] || fail "without an HE-AAC encoder the book should be AAC with a note: $format, “$note”"
fi
say "  a book set to HE-AAC was made as $format${note:+ (note: $note)}"

# Signing out ends it.
curl -fsS -X DELETE -b "$jar" -c "$jar" "$base/api/session" >/dev/null
code="$(curl -s -o /dev/null -w '%{http_code}' -b "$jar" "$base/api/state")"
[ "$code" = 401 ] || fail "the library answered ($code) after signing out"
post /api/session "{\"password\":\"$password\"}" >/dev/null
get /api/state >/dev/null || fail "signing in again didn't work"
say "  signed out and in again"

say "OK: $image works"
