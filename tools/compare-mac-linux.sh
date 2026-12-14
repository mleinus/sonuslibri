#!/bin/bash
# Makes the same audiobook with the Mac app and with sonuslibri in a Linux container, and
# compares the two files: tags, chapters, languages, brand, tracks and length, side by side.
# Ends with 1 on any difference but the ones expected of two different encoders.
#
# Needs: the Mac app built (make app), Apple's `container` tool started, ffmpeg and ffprobe
# on the Mac (they make the test audio and read both results the same way).
# Usage: tools/compare-mac-linux.sh [work-folder]
set -euo pipefail
cd "$(dirname "$0")/.."
APP="Build/SonusLibri.app/Contents/MacOS/SonusLibri"
IMAGE="${LINUX_TEST_IMAGE:-sonuslibri-test:1}"
WORK="${1:-$(mktemp -d)}"
BOOK="$WORK/in/Try Create"
rm -rf "$WORK/in" "$WORK/mac" "$WORK/linux" "$WORK/data"
mkdir -p "$BOOK" "$WORK/mac" "$WORK/linux" "$WORK/data"

# Three chapters of different lengths and pitches; the second in stereo at another rate.
ffmpeg -hide_banner -loglevel error -y -f lavfi -i "sine=frequency=300:duration=20" -ac 1 -ar 44100 "$BOOK/01 Alku.wav"
ffmpeg -hide_banner -loglevel error -y -f lavfi -i "sine=frequency=500:duration=31.5" -ac 2 -ar 48000 "$BOOK/02 Keskikohta.wav"
ffmpeg -hide_banner -loglevel error -y -f lavfi -i "sine=frequency=700:duration=12.25" -ac 1 -ar 44100 "$BOOK/03 Loppu.wav"

echo "Mac: $APP --try-create"
"$APP" --try-create "$WORK/mac" "$BOOK"/*.wav > "$WORK/mac.log" 2>&1 || { cat "$WORK/mac.log"; exit 1; }

echo "Linux: sonuslibri create (in $IMAGE)"
cp linux/Package.resolved Package.resolved
container run --rm --memory 6g --cpus 6 -v "$PWD":/src:ro -v "$HOME/Library/Caches/sonuslibri-linux-build":/build \
  -v "$WORK":/work -w /src "$IMAGE" sh -c \
  'swift build --force-resolved-versions --product sonuslibri --scratch-path /build >/work/linux-build.log 2>&1 || { tail -20 /work/linux-build.log; exit 1; }
   /build/debug/sonuslibri create "/work/in/Try Create" --to /work/linux --data /work/data' > "$WORK/linux.json" 2> "$WORK/linux.log" \
  || { cat "$WORK/linux.log" "$WORK/linux.json"; exit 1; }

MAC=$(find "$WORK/mac" -name '*.m4b' | head -1)
LINUX=$(find "$WORK/linux" -name '*.m4b' | head -1)
[ -n "$MAC" ] && [ -n "$LINUX" ] || { echo "A file is missing: mac='$MAC' linux='$LINUX'"; exit 1; }
for side in mac linux; do
  file="$MAC"; [ $side = linux ] && file="$LINUX"
  ffprobe -v error -print_format json -show_format -show_streams -show_chapters "$file" > "$WORK/$side.json.probe"
done
echo "Mac:   $MAC"
echo "Linux: $LINUX"
python3 - "$WORK/mac.json.probe" "$WORK/linux.json.probe" <<'PY'
import json, sys
mac, linux = (json.load(open(p)) for p in sys.argv[1:3])
rows, bad = [], 0

def row(name, a, b, same=None, expected=False):
    global bad
    ok = (a == b) if same is None else same
    mark = "  " if ok else ("~ " if expected else "!!")
    if not ok and not expected: bad += 1
    rows.append((mark, name, str(a), str(b)))

def near(a, b, by): return a is not None and b is not None and abs(float(a) - float(b)) <= by

fm, fl = mac["format"], linux["format"]
tm = {k.lower(): v for k, v in fm.get("tags", {}).items()}
tl = {k.lower(): v for k, v in fl.get("tags", {}).items()}
for key in ("major_brand", "minor_version", "compatible_brands"):
    row("brand: " + key, tm.pop(key, None), tl.pop(key, None))
# Two encoders pad a file's end differently: lengths within a tenth of a second are the same book.
row("length (s)", fm.get("duration"), fl.get("duration"), near(fm.get("duration"), fl.get("duration"), 0.1))
for key in sorted(set(tm) | set(tl)):
    if key == "creation_time":
        # Two files made a moment apart: both must say when, not say the same.
        row("tag: " + key, tm.get(key), tl.get(key), bool(tm.get(key)) and bool(tl.get(key)))
        continue
    # Who encoded it names the system, so it is meant to differ. iTunSMPB is Apple's encoder's
    # note of the silence it adds at both ends; FFmpeg says the same with an edit list.
    row("tag: " + key, tm.get(key), tl.get(key), expected=key in ("encoder", "itunsmpb"))

def streams(probe):
    out = []
    for s in probe["streams"]:
        tags = {k.lower(): v for k, v in s.get("tags", {}).items()}
        kind = s.get("codec_type")
        out.append({"kind": kind, "codec": s.get("codec_name"), "tag": s.get("codec_tag_string"),
                    "rate": s.get("sample_rate"), "channels": s.get("channels"), "language": tags.get("language"),
                    "handler": tags.get("handler_name"), "default": s.get("disposition", {}).get("default"),
                    "pic": s.get("disposition", {}).get("attached_pic")})
    return out
sm, sl = streams(mac), streams(linux)
row("tracks", [s["kind"] for s in sm], [s["kind"] for s in sl])
for i in range(min(len(sm), len(sl))):
    for key in ("codec", "tag", "rate", "channels", "language", "default"):
        # The chapters' names are a text track either way: Apple's writer makes the newer kind
        # ("tx3g"), FFmpeg the QuickTime kind ("text") that players have read for longer.
        row(f"track {i + 1} ({sm[i]['kind']}): {key}", sm[i][key], sl[i][key], expected=key == "tag" and sm[i]["kind"] == "data")
    # The handler's name is a label for people reading the file's structure; players don't use it.
    row(f"track {i + 1} ({sm[i]['kind']}): handler", sm[i]["handler"], sl[i]["handler"], expected=True)

cm, cl = mac.get("chapters", []), linux.get("chapters", [])
row("chapters", len(cm), len(cl))
for i in range(min(len(cm), len(cl))):
    row(f"chapter {i + 1}: title", cm[i].get("tags", {}).get("title"), cl[i].get("tags", {}).get("title"))
    for key in ("start_time", "end_time"):
        # The last chapter ends with the file, so it shares the length's allowance.
        by = 0.1 if key == "end_time" and i == len(cm) - 1 else 0.002
        row(f"chapter {i + 1}: {key}", cm[i].get(key), cl[i].get(key), near(cm[i].get(key), cl[i].get(key), by))

width = max(len(r[1]) for r in rows)
wa = min(44, max(len(r[2]) for r in rows))
print(f"   {'':{width}}  {'Mac':{wa}}  Linux")
for mark, name, a, b in rows:
    print(f"{mark} {name:{width}}  {a[:wa]:{wa}}  {b[:60]}")
print()
print("No differences." if bad == 0 else f"{bad} difference(s) marked !! (~ marks the ones expected of two encoders).")
sys.exit(1 if bad else 0)
PY
