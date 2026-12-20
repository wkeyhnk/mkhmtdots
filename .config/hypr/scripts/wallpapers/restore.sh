#!/usr/bin/env bash
# Restore the last wallpaper from state, or pick a random static one.
set -u

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib.sh
. "$SCRIPT_DIR/lib.sh"

if [ -f "$STATE" ]; then
    saved_path="$(state_get path)"
    if [ -n "$saved_path" ] && [ -f "$saved_path" ]; then
        exec "$SCRIPT_DIR/set.sh" "$saved_path"
    fi
fi

exec "$SCRIPT_DIR/set-random.sh"
