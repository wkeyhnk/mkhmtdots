#!/usr/bin/env bash
# Generate matugen + pywal colours from a wallpaper and apply them everywhere
# (quickshell, kitty, rofi, mako, hyprland, hyprlock, nvim, keyboard, Firefox,
# Discord). Uses the shared wallpaper helper so the theme matches the
# wallpaper scripts exactly.
#
# Usage: ./scripts/apply-matugen.sh [/path/to/wallpaper]
# With no argument it picks the first static image in ~/.config/wallpapers.
set -u

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# Prefer the installed helper; fall back to the repo copy during a clean
# checkout (install.sh copies .config before running this script anyway).
LIB=""
for candidate in \
    "$HOME/.config/hypr/scripts/wallpapers/lib.sh" \
    "$SCRIPT_DIR/../.config/hypr/scripts/wallpapers/lib.sh"; do
    if [ -f "$candidate" ]; then
        LIB="$candidate"
        break
    fi
done

if [ -z "$LIB" ]; then
    echo "apply-matugen: wallpaper lib.sh not found" >&2
    exit 1
fi
# shellcheck source=../.config/hypr/scripts/wallpapers/lib.sh
. "$LIB"

WALL="${1:-}"
if [ -z "$WALL" ]; then
    WALL="$(find "$WALL_DIR" -maxdepth 1 -type f \
        \( -iname '*.jpg' -o -iname '*.jpeg' -o -iname '*.png' -o -iname '*.webp' -o -iname '*.gif' \) \
        2>/dev/null | sort | head -n 1)"
fi

if [ -z "$WALL" ] || [ ! -f "$WALL" ]; then
    echo "No wallpaper found — skipping matugen."
    exit 0
fi

# A video source has no palette of its own; use an extracted frame instead.
if is_video_file "$WALL"; then
    frame="$(extract_frame "$WALL" 2>/dev/null || true)"
    if [ -z "$frame" ] || [ ! -f "$frame" ]; then
        echo "Could not extract a frame from $WALL — skipping matugen."
        exit 0
    fi
    WALL="$frame"
fi

echo "Generating matugen/pywal colours from: $WALL"
apply_colors "$WALL" || true

echo "Theme applied."
