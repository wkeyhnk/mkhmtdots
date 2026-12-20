#!/usr/bin/env bash
# Generate poster thumbnails for live wallpapers in $CACHE/live-thumbs.
# With arguments: only those video files. Without: all videos in LIVE_DIR.
set -u

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib.sh
. "$SCRIPT_DIR/lib.sh"

THUMB_DIR="$CACHE/live-thumbs"
mkdir -p "$THUMB_DIR" 2>/dev/null || true

videos=()
if [ "$#" -gt 0 ]; then
    for arg in "$@"; do
        if [ -f "$arg" ]; then
            videos+=("$arg")
        else
            echo "live-thumb: file not found: $arg" >&2
        fi
    done
elif [ -d "$LIVE_DIR" ]; then
    while IFS= read -r -d '' file; do
        videos+=("$file")
    done < <(find "$LIVE_DIR" -maxdepth 1 -type f \
        \( -iname '*.mp4' -o -iname '*.webm' -o -iname '*.mkv' -o -iname '*.mov' -o -iname '*.m4v' -o -iname '*.avi' \) \
        -print0 2>/dev/null)
fi

if [ "${#videos[@]}" -eq 0 ]; then
    exit 0
fi
if ! command -v ffmpeg >/dev/null 2>&1; then
    echo "live-thumb: ffmpeg not found" >&2
    exit 1
fi

for video in "${videos[@]}"; do
    name="${video##*/}"
    stem="${name%.*}"
    [ -n "$stem" ] || stem="$name"
    poster="$THUMB_DIR/${stem}.jpg"

    [ -s "$poster" ] && continue

    if ffmpeg -hide_banner -loglevel error -y -ss 1 -i "$video" \
        -frames:v 1 -vf "scale=640:-2" -q:v 3 "$poster" >/dev/null 2>&1; then
        continue
    fi

    # Very short clips may not have a frame at 1s; retry from the start.
    if ffmpeg -hide_banner -loglevel error -y -ss 0 -i "$video" \
        -frames:v 1 -vf "scale=640:-2" -q:v 3 "$poster" >/dev/null 2>&1; then
        continue
    fi

    rm -f "$poster"
    echo "live-thumb: failed to generate poster for $video" >&2
done
