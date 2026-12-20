#!/usr/bin/env bash
# Shared helpers for mkhmtdots wallpaper scripts.
# Source this file from the scripts in this directory.

WALL_DIR="$HOME/.config/wallpapers"
LIVE_DIR="$WALL_DIR/live"
CACHE="$HOME/.cache/mkhmtdots"
STATE="$CACHE/wallpaper.state"

export PATH="$HOME/.local/bin:$PATH"

mkdir -p "$CACHE" 2>/dev/null || true

# ---------------------------------------------------------------------------
# File type helpers
# ---------------------------------------------------------------------------

is_video_file() {
    local file="${1:-}"
    local ext
    ext="${file##*.}"
    ext="${ext,,}"
    case "$ext" in
        mp4|webm|mkv|mov|m4v|avi) return 0 ;;
        *) return 1 ;;
    esac
}

# ---------------------------------------------------------------------------
# Hyprland socket handling
# ---------------------------------------------------------------------------

# Make sure hyprctl talks to the running Hyprland instance. The environment
# often still carries a stale HYPRLAND_INSTANCE_SIGNATURE after a restart (or
# when launched from an old terminal), so fall back to the newest socket dir.
ensure_hypr_socket() {
    command -v hyprctl >/dev/null 2>&1 || return 1

    if hyprctl -j monitors >/dev/null 2>&1; then
        return 0
    fi

    local uid runtime root candidate sig
    local orig_sig="${HYPRLAND_INSTANCE_SIGNATURE:-}"
    local -a roots candidates
    uid="$(id -u)"
    runtime="${XDG_RUNTIME_DIR:-/run/user/$uid}"
    roots=("$runtime/hypr" "/run/user/$uid/hypr")

    candidates=()
    while IFS= read -r candidate; do
        [ -n "$candidate" ] && candidates+=("$candidate")
    done < <(
        for root in "${roots[@]}"; do
            [ -d "$root" ] || continue
            find "$root" -mindepth 1 -maxdepth 1 -type d -printf '%T@ %p\n' 2>/dev/null
        done | sort -rn | cut -d' ' -f2-
    )

    for candidate in "${candidates[@]}"; do
        [ -d "$candidate" ] || continue
        sig="$(basename "$candidate")"
        export HYPRLAND_INSTANCE_SIGNATURE="$sig"
        if hyprctl -j monitors >/dev/null 2>&1; then
            return 0
        fi
    done

    if [ -n "$orig_sig" ]; then
        export HYPRLAND_INSTANCE_SIGNATURE="$orig_sig"
    else
        unset HYPRLAND_INSTANCE_SIGNATURE
    fi
    return 1
}

# Print the names of active (non-disabled) monitors, one per line.
hypr_monitors() {
    local out="" monitors_json=""
    if command -v hyprctl >/dev/null 2>&1; then
        ensure_hypr_socket || true
        monitors_json="$(hyprctl -j monitors 2>/dev/null || true)"
        if [ -n "$monitors_json" ]; then
            if command -v jq >/dev/null 2>&1; then
                out="$(printf '%s' "$monitors_json" | jq -r '.[] | select(.disabled != true) | .name' 2>/dev/null || true)"
            elif command -v python3 >/dev/null 2>&1; then
                out="$(printf '%s' "$monitors_json" | python3 -c '
import json, sys
try:
    data = json.load(sys.stdin)
except Exception:
    sys.exit(0)
for m in data:
    if not m.get("disabled", False):
        name = m.get("name")
        if name:
            print(name)
' 2>/dev/null || true)"
            else
                out="$(printf '%s' "$monitors_json" | awk '
BEGIN { RS = "{" }
/"name"/ && !/"disabled"[[:space:]]*:[[:space:]]*true/ {
    if (match($0, /"name"[[:space:]]*:[[:space:]]*"[^"]*"/)) {
        s = substr($0, RSTART, RLENGTH)
        sub(/^[^:]*:[[:space:]]*"/, "", s)
        sub(/"$/, "", s)
        if (s != "") print s
    }
}' 2>/dev/null || true)"
            fi
        fi
    fi

    if [ -z "$out" ]; then
        out="${MKHMT_PRIMARY_MONITOR:-DP-3}"
    fi
    printf '%s\n' "$out" | sed '/^[[:space:]]*$/d'
}

# ---------------------------------------------------------------------------
# Frame extraction / posters
# ---------------------------------------------------------------------------

# Extract a still from a video into $CACHE/live-frame.jpg and print its path.
# Tries 3s in, then falls back to the very first frame. Non-fatal by design.
extract_frame() {
    local video="${1:-}"
    local frame="$CACHE/live-frame.jpg"
    local err=""

    mkdir -p "$CACHE" 2>/dev/null || true
    rm -f "$frame"

    if [ -z "$video" ] || [ ! -f "$video" ]; then
        echo "extract_frame: video not found: $video" >&2
        printf '%s\n' "$frame"
        return 1
    fi
    if ! command -v ffmpeg >/dev/null 2>&1; then
        echo "extract_frame: ffmpeg not found" >&2
        printf '%s\n' "$frame"
        return 1
    fi

    err="$(ffmpeg -hide_banner -loglevel error -y -ss 3 -i "$video" \
        -frames:v 1 -vf "scale='min(1920,iw)':-2" -q:v 2 "$frame" 2>&1)" || true
    if [ ! -s "$frame" ]; then
        [ -n "$err" ] && echo "extract_frame: seek 3s failed: $err" >&2
        err="$(ffmpeg -hide_banner -loglevel error -y -ss 0 -i "$video" \
            -frames:v 1 -vf "scale='min(1920,iw)':-2" -q:v 2 "$frame" 2>&1)" || true
    fi

    if [ ! -s "$frame" ]; then
        [ -n "$err" ] && echo "extract_frame: first frame failed: $err" >&2
        rm -f "$frame"
        printf '%s\n' "$frame"
        return 1
    fi

    printf '%s\n' "$frame"
    return 0
}

# ---------------------------------------------------------------------------
# State persistence
# ---------------------------------------------------------------------------

save_state() {
    local type="$1"
    local path="$2"
    mkdir -p "$CACHE" 2>/dev/null || true
    {
        printf 'type=%s\n' "$type"
        printf 'path=%s\n' "$path"
    } > "$STATE"
}

state_get() {
    local key="$1"
    local line
    [ -f "$STATE" ] || return 0
    while IFS= read -r line; do
        case "$line" in
            "$key="*) printf '%s\n' "${line#*=}"; return 0 ;;
        esac
    done < "$STATE"
    return 0
}

# ---------------------------------------------------------------------------
# Wallpaper backends
# ---------------------------------------------------------------------------

stop_mpvpaper() {
    pkill -x mpvpaper 2>/dev/null || true
    local i
    for i in 1 2 3 4 5 6 7 8 9 10; do
        pgrep -x mpvpaper >/dev/null 2>&1 || return 0
        sleep 0.2
    done
    pkill -9 -x mpvpaper 2>/dev/null || true
}

ensure_awww_daemon() {
    if pgrep -x awww-daemon >/dev/null 2>&1; then
        return 0
    fi
    if ! command -v awww-daemon >/dev/null 2>&1; then
        echo "awww-daemon not found" >&2
        return 1
    fi

    nohup awww-daemon >/dev/null 2>&1 &

    local i
    for i in $(seq 1 30); do
        if pgrep -x awww-daemon >/dev/null 2>&1; then
            sleep 0.2
            return 0
        fi
        sleep 0.1
    done
    return 1
}

# ---------------------------------------------------------------------------
# Colour generation (matugen + pywal)
# ---------------------------------------------------------------------------

# Generate ~/.cache/wal/discord.css from colors.json if pywal's template did
# not already produce it (e.g. templates were not installed yet).
ensure_wal_discord_css() {
    local wal_dir="$HOME/.cache/wal"
    local css="$wal_dir/discord.css"
    local json="$wal_dir/colors.json"

    [ -s "$css" ] && return 0
    [ -s "$json" ] || return 0
    command -v python3 >/dev/null 2>&1 || return 0

    python3 - "$json" "$css" <<'PY' >/dev/null 2>&1 || true
import json
import sys

src, dst = sys.argv[1], sys.argv[2]
with open(src, encoding="utf-8") as fh:
    data = json.load(fh)

colors = data.get("colors", {}) or {}
special = data.get("special", {}) or {}


def value(key):
    v = colors.get(key) or special.get(key) or "#000000"
    v = str(v)
    if not v.startswith("#"):
        v = "#" + v
    return v


keys = ["background", "foreground"] + [f"color{i}" for i in range(16)]
lines = ["/* Generated from pywal colors.json */", ":root {"]
for key in keys:
    lines.append(f"    --{key}: {value(key)};")
lines.append("}")
with open(dst, "w", encoding="utf-8") as fh:
    fh.write("\n".join(lines) + "\n")
PY
}

# Apply matugen + pywal colours from an image (or extracted video frame).
apply_colors() {
    local source="${1:-}"

    if [ -z "$source" ] || [ ! -f "$source" ]; then
        echo "apply_colors: source not found: $source" >&2
        return 1
    fi

    # --- matugen: primary colour generator (quickshell, kitty, rofi, mako,
    # hyprland, hyprlock, nvim, keyboard) ---
    if command -v matugen >/dev/null 2>&1; then
        echo "Generating matugen colors from: $source"
        if ! matugen image "$source" --type scheme-content --mode dark --prefer saturation; then
            echo "apply_colors: matugen failed for $source" >&2
        fi
    else
        echo "apply_colors: matugen not installed, skipping matugen" >&2
    fi

    # Reload Hyprland colours and restore workspace slide direction (reload
    # resets animations.lua). Use the live Hyprland socket, not a stale env.
    if command -v hyprctl >/dev/null 2>&1; then
        ensure_hypr_socket || true
        hyprctl reload >/dev/null 2>&1 || true
        local ws_style
        ws_style="$(cat "$HOME/.cache/quickshell-ws-anim" 2>/dev/null || echo slide)"
        [ -n "$ws_style" ] || ws_style="slide"
        hyprctl eval "hl.animation({ leaf = 'workspaces', enabled = true, speed = 5, bezier = 'wind', style = '$ws_style' })" >/dev/null 2>&1 || true
    fi

    # Live-reload kitty colours (re-reads its matugen include).
    pkill -USR1 kitty 2>/dev/null || true

    # Keyboard backlight from matugen (best-effort, background).
    local kb="$HOME/.config/keyboard/set-color-keyboard.sh"
    if [ -f "$kb" ]; then
        ( bash "$kb" >/dev/null 2>&1 || true ) &
    fi

    # --- pywal: kept only for Firefox (pywalfox) and Discord ---
    if command -v wal >/dev/null 2>&1; then
        local wal_out=""
        # -n: don't touch the X11 wallpaper; -s/-t: don't touch terminal/tty.
        if wal_out="$(wal -i "$source" -n -s -t 2>&1)"; then
            echo "pywal applied successfully"
            ensure_wal_discord_css || true
            if command -v pywalfox >/dev/null 2>&1; then
                ( timeout 5 pywalfox update >/dev/null 2>&1 || true ) &
            fi
        else
            echo "apply_colors: pywal failed for $source: $wal_out" >&2
        fi
    else
        echo "apply_colors: wal not installed, skipping pywal" >&2
    fi

    return 0
}
