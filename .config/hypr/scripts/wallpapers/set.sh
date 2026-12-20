#!/usr/bin/env bash
# Unified wallpaper setter: static images via awww, videos via mpvpaper.
set -u

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib.sh
. "$SCRIPT_DIR/lib.sh"

WALL="${1:-}"
if [ -z "$WALL" ]; then
    echo "Usage: set.sh <wallpaper>" >&2
    exit 1
fi

if [ ! -f "$WALL" ]; then
    echo "Wallpaper not found: $WALL" >&2
    exit 1
fi

# Normalise to an absolute path so the saved state stays valid.
case "$WALL" in
    /*) ;;
    *) WALL="$(cd "$(dirname "$WALL")" && pwd)/$(basename "$WALL")" ;;
esac

if is_video_file "$WALL"; then
    exec "$SCRIPT_DIR/set-live.sh" "$WALL"
fi

# Static image: stop any live wallpaper first.
stop_mpvpaper

if ! ensure_awww_daemon; then
    echo "awww-daemon failed to start" >&2
    exit 1
fi

if ! command -v awww >/dev/null 2>&1; then
    echo "awww not installed" >&2
    exit 1
fi

if ! awww img --transition-type center --transition-step 90 "$WALL"; then
    echo "Failed to set wallpaper with awww: $WALL" >&2
    exit 1
fi
echo "Wallpaper set successfully"

apply_colors "$WALL"
save_state static "$WALL"
