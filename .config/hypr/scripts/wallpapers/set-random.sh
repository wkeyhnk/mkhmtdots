#!/usr/bin/env bash
# Set a random static wallpaper.
set -u

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib.sh
. "$SCRIPT_DIR/lib.sh"

wall="$(bash "$SCRIPT_DIR/random.sh" 2>/dev/null || true)"
if [ -z "$wall" ]; then
    echo "No static wallpapers found in $WALL_DIR" >&2
    exit 1
fi

exec "$SCRIPT_DIR/set.sh" "$wall"
