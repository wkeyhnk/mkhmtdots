#!/usr/bin/env bash
# Pick a wallpaper (static image or live video) with rofi and apply it.
set -u

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib.sh
. "$SCRIPT_DIR/lib.sh"

if [ ! -d "$WALL_DIR" ]; then
    echo "Cannot find directory with wallpapers: $WALL_DIR" >&2
    exit 1
fi
if ! command -v rofi >/dev/null 2>&1; then
    echo "rofi not installed" >&2
    exit 1
fi

declare -A choices=()
entries=()

# Static wallpapers: top-level images only.
while IFS= read -r -d '' file; do
    name="${file##*/}"
    label="$name"
    # Avoid colliding with a live entry label.
    if [ -n "${choices[$label]+x}" ]; then
        label="$file"
    fi
    choices["$label"]="$file"
    entries+=("$label")
done < <(find "$WALL_DIR" -maxdepth 1 -type f \
    \( -iname '*.jpg' -o -iname '*.jpeg' -o -iname '*.png' -o -iname '*.webp' -o -iname '*.gif' \) \
    -printf '%p\0' 2>/dev/null | sort -z)

# Live wallpapers: video files in live/.
if [ -d "$LIVE_DIR" ]; then
    while IFS= read -r -d '' file; do
        name="${file##*/}"
        label="LIVE  live/$name"
        choices["$label"]="$file"
        entries+=("$label")
    done < <(find "$LIVE_DIR" -maxdepth 1 -type f \
        \( -iname '*.mp4' -o -iname '*.webm' -o -iname '*.mkv' -o -iname '*.mov' -o -iname '*.m4v' -o -iname '*.avi' \) \
        -printf '%p\0' 2>/dev/null | sort -z)
fi

if [ "${#entries[@]}" -eq 0 ]; then
    echo "No wallpapers found in $WALL_DIR" >&2
    exit 1
fi

selected="$(printf '%s\n' "${entries[@]}" | rofi -dmenu -i -p "Select wallpaper")" || true
[ -n "$selected" ] || exit 1

wall="${choices[$selected]:-}"
if [ -z "$wall" ]; then
    echo "Unknown selection: $selected" >&2
    exit 1
fi

echo "Setting wallpaper: $selected"
exec "$SCRIPT_DIR/set.sh" "$wall"
