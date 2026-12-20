#!/usr/bin/env bash
# Live wallpaper setter via mpvpaper (one mpvpaper process per monitor).
set -u

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib.sh
. "$SCRIPT_DIR/lib.sh"

VIDEO="${1:-}"
if [ -z "$VIDEO" ]; then
    echo "Usage: set-live.sh <video>" >&2
    exit 1
fi
if [ ! -f "$VIDEO" ]; then
    echo "Video not found: $VIDEO" >&2
    exit 1
fi

case "$VIDEO" in
    /*) ;;
    *) VIDEO="$(cd "$(dirname "$VIDEO")" && pwd)/$(basename "$VIDEO")" ;;
esac

# Hardware acceleration overrides (optional, from hardware.env).
if [ -f "$HOME/.config/hypr/scripts/hardware.env" ]; then
    # shellcheck disable=SC1091
    . "$HOME/.config/hypr/scripts/hardware.env"
fi
export MKHMT_HWDEC="${MKHMT_HWDEC:-vaapi}"
export MKHMT_RENDER_NODE="${MKHMT_RENDER_NODE:-/dev/dri/renderD128}"
export MKHMT_VAAPI_ENCODER="${MKHMT_VAAPI_ENCODER:-}"

if ! command -v mpvpaper >/dev/null 2>&1; then
    echo "mpvpaper not installed" >&2
    exit 1
fi

# Extract a representative frame for colour generation (3s in, 0s fallback).
frame=""
frame="$(extract_frame "$VIDEO")" || true

# Stop the previous live wallpaper before starting new instances.
stop_mpvpaper

mapfile -t monitors < <(hypr_monitors)
if [ "${#monitors[@]}" -eq 0 ]; then
    monitors=("${MKHMT_PRIMARY_MONITOR:-DP-3}")
fi

log_file="$CACHE/mpvpaper.log"
mkdir -p "$CACHE" 2>/dev/null || true

mpvpaper_count() {
    pgrep -x mpvpaper 2>/dev/null | wc -l | tr -d '[:space:]'
}

# Launch mpvpaper for one monitor and verify it is still alive after 1s.
# -f forks mpvpaper into the background, so this call returns immediately.
start_monitor() {
    local out="$1"
    local opts="$2"
    local before after

    before="$(mpvpaper_count)"
    mpvpaper -f -p -a full -o "$opts" "$out" "$VIDEO" >>"$log_file" 2>&1 || true
    sleep 1
    after="$(mpvpaper_count)"
    [ "$after" -gt "$before" ]
}

started_monitors=0
for out in "${monitors[@]}"; do
    hw_opts="no-audio loop hwdec=${MKHMT_HWDEC} gpu-api=vulkan profile=high-quality deband=yes"
    if start_monitor "$out" "$hw_opts"; then
        started_monitors=$((started_monitors + 1))
        continue
    fi

    echo "set-live: mpvpaper with hwdec=${MKHMT_HWDEC} failed on ${out}, falling back to software hwdec=no" >&2
    printf '%s set-live: hwdec=%s failed on %s; retrying with hwdec=no\n' \
        "$(date '+%Y-%m-%d %H:%M:%S')" "$MKHMT_HWDEC" "$out" >>"$log_file"

    sw_opts="no-audio loop hwdec=no gpu-api=vulkan profile=high-quality deband=yes"
    if start_monitor "$out" "$sw_opts"; then
        started_monitors=$((started_monitors + 1))
    else
        echo "set-live: mpvpaper failed on ${out} even with software decoding; see ${log_file}" >&2
        printf '%s set-live: mpvpaper failed on %s even with hwdec=no\n' \
            "$(date '+%Y-%m-%d %H:%M:%S')" "$out" >>"$log_file"
    fi
done

if [ "$started_monitors" -eq 0 ]; then
    echo "set-live: couldn't start mpvpaper on any monitor, keeping previous wallpaper; see ${log_file}" >&2
    exit 1
fi

if [ -n "$frame" ] && [ -f "$frame" ]; then
    apply_colors "$frame"
else
    echo "set-live: no frame extracted from $VIDEO, skipping colour generation" >&2
fi

save_state live "$VIDEO"

# Generate/refresh the picker poster in the background (best-effort).
if [ -x "$SCRIPT_DIR/live-thumb.sh" ]; then
    ( "$SCRIPT_DIR/live-thumb.sh" "$VIDEO" >/dev/null 2>&1 || true ) &
fi

echo "Live wallpaper set: $VIDEO"
