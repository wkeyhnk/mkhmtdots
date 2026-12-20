#!/usr/bin/env bash
# Detect GPU, VAAPI capabilities, monitors and temperature sensors, then write
# runtime Hyprland configs and a shell env file for the current machine.
set -euo pipefail

if [[ -n "${HOME:-}" ]]; then
  HOME_DIR="$HOME"
else
  HOME_DIR="$(getent passwd "$(id -u)" 2>/dev/null | cut -d: -f6 || true)"
  [[ -n "$HOME_DIR" ]] || HOME_DIR="/tmp"
fi

CONFIG_DIR="${HOME_DIR}/.config"
HYPR_CONFIG_DIR="${CONFIG_DIR}/hypr/configs"
SCRIPTS_DIR="${CONFIG_DIR}/hypr/scripts"
HARDWARE_LUA="${HYPR_CONFIG_DIR}/hardware.generated.lua"
MONITORS_LUA="${HYPR_CONFIG_DIR}/monitors.generated.lua"
HARDWARE_ENV="${SCRIPTS_DIR}/hardware.env"

mkdir -p "$HYPR_CONFIG_DIR" "$SCRIPTS_DIR"

warn() { printf 'warning: %s\n' "$*" >&2; }

# ── GPU detection ────────────────────────────────────────────────────────────

gpu_card=""
gpu_vendor="unknown"
gpu_vendor_id=""
gpu_device_id=""
gpu_driver=""
gpu_model=""
gpu_pci_slot=""
gpu_lspci_info=""

cards=()
for card_dir in /sys/class/drm/card*; do
  [[ -d "$card_dir/device" ]] || continue
  base="$(basename "$card_dir")"
  [[ "$base" =~ ^card[0-9]+$ ]] || continue
  [[ -r "$card_dir/device/vendor" ]] || continue
  cards+=("$card_dir")
done

# Prefer a discrete/AMD/NVIDIA card when the machine has several GPUs.
if [[ ${#cards[@]} -gt 0 ]]; then
  best_score=-1
  for cand in "${cards[@]}"; do
    c_vendor="$(cat "$cand/device/vendor" 2>/dev/null || true)"
    c_vendor="${c_vendor,,}"
    c_driver=""
    if [[ -e "$cand/device/driver" ]]; then
      c_driver="$(basename "$(readlink -f "$cand/device/driver" 2>/dev/null || true)" 2>/dev/null || true)"
    fi
    c_score=0
    case "$c_vendor:$c_driver" in
      0x10de:*|*:nvidia|*:nouveau) c_score=40 ;;
      0x1002:*|*:amdgpu|*:radeon)  c_score=30 ;;
      0x8086:*|*:i915|*:xe)       c_score=10 ;;
    esac
    # On hybrid systems boot_vga=1 is usually the integrated GPU: prefer a
    # separate discrete card when more than one GPU is present.
    if [[ ${#cards[@]} -gt 1 && -r "$cand/device/boot_vga" ]]; then
      c_boot_vga="$(cat "$cand/device/boot_vga" 2>/dev/null || true)"
      if [[ "$c_boot_vga" == "0" && "$c_score" -gt 0 ]]; then
        c_score=$((c_score + 25))
      fi
    fi
    if [[ "$c_score" -gt "$best_score" ]]; then
      best_score="$c_score"
      gpu_card="$cand"
    fi
  done
  [[ -n "$gpu_card" ]] || gpu_card="${cards[0]}"

  gpu_vendor_id="$(cat "$gpu_card/device/vendor" 2>/dev/null || true)"
  gpu_vendor_id="${gpu_vendor_id,,}"
  gpu_device_id="$(cat "$gpu_card/device/device" 2>/dev/null || true)"
  gpu_device_id="${gpu_device_id,,}"
  if [[ -e "$gpu_card/device/driver" ]]; then
    gpu_driver="$(basename "$(readlink -f "$gpu_card/device/driver" 2>/dev/null || true)" 2>/dev/null || true)"
  fi
  if [[ -z "$gpu_driver" && -r "$gpu_card/device/uevent" ]]; then
    gpu_driver="$(awk -F= '$1=="DRIVER"{print $2; exit}' "$gpu_card/device/uevent" 2>/dev/null || true)"
  fi
  if [[ -r "$gpu_card/device/uevent" ]]; then
    gpu_pci_slot="$(awk -F= '$1=="PCI_SLOT_NAME"{print $2; exit}' "$gpu_card/device/uevent" 2>/dev/null || true)"
  fi
fi

# lspci fallback for PCI IDs and a human-readable model name.
if command -v lspci >/dev/null 2>&1; then
  if [[ -n "$gpu_pci_slot" ]]; then
    gpu_lspci_info="$(lspci -s "$gpu_pci_slot" -nnk 2>/dev/null || true)"
  fi
  if [[ -z "$gpu_lspci_info" ]]; then
    gpu_lspci_info="$(lspci -nnk 2>/dev/null | grep -A3 -Ei 'VGA compatible controller|3D controller|Display controller' | head -n4 || true)"
  fi

  if [[ -z "$gpu_vendor_id" ]]; then
    line="$(printf '%s\n' "$gpu_lspci_info" | head -n1 || true)"
    if [[ "$line" =~ \[([0-9a-fA-F]{4}):([0-9a-fA-F]{4})\] ]]; then
      gpu_vendor_id="${BASH_REMATCH[1],,}"
      gpu_device_id="${BASH_REMATCH[2],,}"
    fi
  fi
  if [[ -z "$gpu_driver" ]]; then
    gpu_driver="$(printf '%s\n' "$gpu_lspci_info" | awk -F': ' '/Kernel driver in use:/{print $2; exit}' || true)"
  fi
fi

# Vendor from PCI ID, then from render node, then from driver name.
case "$gpu_vendor_id" in
  0x1002) gpu_vendor="AMD" ;;
  0x10de) gpu_vendor="NVIDIA" ;;
  0x8086) gpu_vendor="Intel" ;;
  *) gpu_vendor="unknown" ;;
esac

if [[ "$gpu_vendor" == "unknown" ]]; then
  for rdir in /sys/class/drm/renderD*; do
    [[ -r "$rdir/device/vendor" ]] || continue
    rv="$(cat "$rdir/device/vendor" 2>/dev/null || true)"
    rv="${rv,,}"
    case "$rv" in
      0x1002) gpu_vendor="AMD"; gpu_vendor_id="$rv" ;;
      0x10de) gpu_vendor="NVIDIA"; gpu_vendor_id="$rv" ;;
      0x8086) gpu_vendor="Intel"; gpu_vendor_id="$rv" ;;
    esac
    [[ "$gpu_vendor" != "unknown" ]] && break
  done
fi

if [[ "$gpu_vendor" == "unknown" ]]; then
  case "$gpu_driver" in
    amdgpu|radeon) gpu_vendor="AMD" ;;
    nvidia|nouveau) gpu_vendor="NVIDIA" ;;
    i915|xe) gpu_vendor="Intel" ;;
  esac
fi

if [[ -n "$gpu_lspci_info" ]]; then
  first_line="$(printf '%s\n' "$gpu_lspci_info" | head -n1 || true)"
  gpu_model="${first_line#*: }"
  gpu_model="$(printf '%s' "$gpu_model" | sed -E 's/^(Advanced Micro Devices, Inc\. \[AMD\/ATI\]|NVIDIA Corporation|Intel Corporation) //; s/ \[[0-9a-fA-F]{4}:[0-9a-fA-F]{4}\].*$//' || true)"
fi
if [[ -z "$gpu_model" ]]; then
  if [[ -n "$gpu_vendor_id" && -n "$gpu_device_id" ]]; then
    gpu_model="PCI ${gpu_vendor_id}:${gpu_device_id}"
  else
    gpu_model="Unknown GPU"
  fi
fi
[[ -n "$gpu_driver" ]] || gpu_driver="unknown"

# ── Render node ──────────────────────────────────────────────────────────────

render_node=""
render_node_fallback=""
card_real=""
[[ -n "$gpu_card" ]] && card_real="$(readlink -f "$gpu_card/device" 2>/dev/null || true)"

for rdir in /sys/class/drm/renderD*; do
  [[ -r "$rdir/device/vendor" ]] || continue
  rnode="/dev/dri/$(basename "$rdir")"
  [[ -z "$render_node_fallback" ]] && render_node_fallback="$rnode"
  rv="$(cat "$rdir/device/vendor" 2>/dev/null || true)"
  rv="${rv,,}"
  rreal="$(readlink -f "$rdir/device" 2>/dev/null || true)"
  if [[ -n "$card_real" && "$rreal" == "$card_real" ]]; then
    render_node="$rnode"
    break
  fi
  if [[ -z "$render_node" && -n "$gpu_vendor_id" && "$rv" == "$gpu_vendor_id" ]]; then
    render_node="$rnode"
  fi
done
if [[ -z "$render_node" ]]; then
  render_node="$render_node_fallback"
fi

vaapi_device=""
if [[ -n "$render_node" && -e "$render_node" ]]; then
  vaapi_device="$render_node"
fi

# ── VAAPI / FFmpeg capability detection ──────────────────────────────────────

vainfo_out=""
vaapi_vld=0
vaapi_h264_enc=0
vaapi_hevc_enc=0

if command -v vainfo >/dev/null 2>&1; then
  if [[ -n "$vaapi_device" ]]; then
    vainfo_out="$(vainfo --display drm --device "$vaapi_device" 2>&1 || true)"
  fi
  if [[ -z "$vainfo_out" ]] || ! printf '%s\n' "$vainfo_out" | grep -q 'VAProfile'; then
    vainfo_out="$(vainfo 2>&1 || true)"
  fi
  if printf '%s\n' "$vainfo_out" | grep -q 'VAEntrypointVLD'; then
    vaapi_vld=1
  fi
  if printf '%s\n' "$vainfo_out" | grep -Eq 'VAProfileH264[A-Za-z0-9]*[[:space:]]*:.*VAEntrypointEncSlice'; then
    vaapi_h264_enc=1
  fi
  if printf '%s\n' "$vainfo_out" | grep -Eq 'VAProfileHEVC[A-Za-z0-9]*[[:space:]]*:.*VAEntrypointEncSlice'; then
    vaapi_hevc_enc=1
  fi
fi

has_ffmpeg=0
ffmpeg_enc_out=""
ffmpeg_dec_out=""
ffmpeg_hwaccels=""
if command -v ffmpeg >/dev/null 2>&1; then
  has_ffmpeg=1
  ffmpeg_enc_out="$(ffmpeg -hide_banner -encoders 2>/dev/null || true)"
  ffmpeg_dec_out="$(ffmpeg -hide_banner -decoders 2>/dev/null || true)"
  ffmpeg_hwaccels="$(ffmpeg -hide_banner -hwaccels 2>/dev/null || true)"
fi

ff_has_encoder() {
  local name="$1"
  [[ -n "$ffmpeg_enc_out" ]] || return 1
  printf '%s\n' "$ffmpeg_enc_out" | grep -Eq "[[:space:]]${name}([[:space:]]|$)"
}

ff_has_decoder() {
  local name="$1"
  [[ -n "$ffmpeg_dec_out" ]] || return 1
  printf '%s\n' "$ffmpeg_dec_out" | grep -Eq "[[:space:]]${name}([[:space:]]|$)"
}

libva_driver_name=""
case "$gpu_vendor" in
  AMD)
    libva_driver_name="radeonsi"
    ;;
  NVIDIA)
    libva_driver_name="nvidia"
    ;;
  Intel)
    dri_dir_found=0
    for d in /usr/lib/dri /usr/lib/x86_64-linux-gnu/dri /usr/lib64/dri; do
      if [[ -e "$d/iHD_drv_video.so" ]]; then
        dri_dir_found=1
        break
      fi
    done
    if printf '%s\n' "$vainfo_out" | grep -qi 'iHD' || [[ "$dri_dir_found" -eq 1 ]]; then
      libva_driver_name="iHD"
    else
      libva_driver_name="i965"
    fi
    ;;
  *)
    libva_driver_name=""
    ;;
esac

hwdec="auto-safe"
case "$gpu_vendor" in
  AMD|Intel)
    if [[ "$vaapi_vld" -eq 1 ]] || { [[ -z "$vainfo_out" && -n "$render_node" ]]; }; then
      hwdec="vaapi"
    fi
    ;;
  NVIDIA)
    if [[ "$has_ffmpeg" -eq 1 ]] && { ff_has_decoder h264_cuvid || ff_has_decoder hevc_cuvid; }; then
      hwdec="nvdec"
    elif [[ "$has_ffmpeg" -eq 1 ]] && printf '%s\n' "$ffmpeg_hwaccels" | grep -qw 'cuda'; then
      hwdec="cuda"
    else
      hwdec="auto-safe"
    fi
    ;;
  *)
    hwdec="auto-safe"
    ;;
esac

vaapi_encoder=""
case "$gpu_vendor" in
  AMD|Intel)
    if [[ "$has_ffmpeg" -eq 1 ]]; then
      if [[ "$vaapi_h264_enc" -eq 1 || -z "$vainfo_out" ]] && ff_has_encoder h264_vaapi; then
        vaapi_encoder="h264_vaapi"
      elif [[ "$vaapi_hevc_enc" -eq 1 || -z "$vainfo_out" ]] && ff_has_encoder hevc_vaapi; then
        vaapi_encoder="hevc_vaapi"
      elif ff_has_encoder h264_nvenc; then
        vaapi_encoder="h264_nvenc"
      elif ff_has_encoder libx264; then
        vaapi_encoder="libx264"
      fi
    fi
    ;;
  NVIDIA)
    if [[ "$has_ffmpeg" -eq 1 ]]; then
      if ff_has_encoder h264_nvenc; then
        vaapi_encoder="h264_nvenc"
      elif ff_has_encoder hevc_nvenc; then
        vaapi_encoder="hevc_nvenc"
      elif ff_has_encoder libx264; then
        vaapi_encoder="libx264"
      fi
    fi
    ;;
  *)
    if [[ "$has_ffmpeg" -eq 1 ]] && ff_has_encoder libx264; then
      vaapi_encoder="libx264"
    fi
    ;;
esac
[[ -n "$vaapi_encoder" ]] || vaapi_encoder="unavailable"

# ── Monitor detection ────────────────────────────────────────────────────────

lua_escape() {
  local s="$1"
  s="${s//\\/\\\\}"
  s="${s//\"/\\\"}"
  printf '%s' "$s"
}

monitor_lines=()
monitors_source="none"
primary_name=""
primary_width=""
primary_height=""
primary_refresh=""
primary_scale=""
primary_from_focus=0
hypr_sig_used=""

find_hyprctl() {
  if [[ -n "${HYPRCTL_BIN:-}" && -x "$HYPRCTL_BIN" ]]; then
    printf '%s\n' "$HYPRCTL_BIN"
    return 0
  fi
  if command -v hyprctl >/dev/null 2>&1; then
    command -v hyprctl
    return 0
  fi
  local p
  for p in "${HOME_DIR}/.local/bin/hyprctl" /usr/bin/hyprctl /usr/local/bin/hyprctl; do
    if [[ -x "$p" ]]; then
      printf '%s\n' "$p"
      return 0
    fi
  done
  return 1
}

query_hypr_monitors() {
  local hyprctl_bin="$1"
  local sig="$2"
  local out
  [[ -n "$hyprctl_bin" ]] || return 1
  if [[ -n "$sig" ]]; then
    out="$(HYPRLAND_INSTANCE_SIGNATURE="$sig" "$hyprctl_bin" monitors -j 2>/dev/null || true)"
  else
    out="$(HYPRLAND_INSTANCE_SIGNATURE="" "$hyprctl_bin" monitors -j 2>/dev/null || true)"
  fi
  [[ "$out" == \[* ]] || return 1
  printf '%s' "$out"
}

parse_hypr_monitors() {
  local json="$1"
  if command -v python3 >/dev/null 2>&1; then
    printf '%s' "$json" | python3 -c '
import json, sys
try:
    data = json.load(sys.stdin)
except Exception:
    sys.exit(1)
if not isinstance(data, list):
    sys.exit(1)
def num(v, default=0.0):
    try:
        return float(v)
    except Exception:
        return default
for m in data:
    if not isinstance(m, dict):
        continue
    rate = num(m.get("refreshRate", 0))
    try:
        w = int(m.get("width", 0))
        h = int(m.get("height", 0))
        x = int(m.get("x", 0))
        y = int(m.get("y", 0))
    except Exception:
        continue
    # Prefer the highest refresh rate available for the active resolution
    # (a monitor may currently be running at 60 Hz while supporting 180 Hz).
    import re
    for mode in m.get("availableModes") or []:
        mm = re.match(r"^(\d+)x(\d+)@([0-9.]+)Hz$", str(mode))
        if mm and int(mm.group(1)) == w and int(mm.group(2)) == h:
            rate = max(rate, num(mm.group(3), 0))
    rs = ("%.2f" % rate).rstrip("0").rstrip(".")
    if not rs or rs == "-0":
        rs = ""
    sc = ("%.2f" % num(m.get("scale", 1), 1.0)).rstrip("0").rstrip(".")
    if not sc:
        sc = "1"
    print("\t".join([
        str(m.get("name", "")), str(w), str(h), rs, str(x), str(y), sc,
        "1" if m.get("focused") else "0",
        "1" if m.get("disabled") else "0",
    ]))
'
    return $?
  elif command -v jq >/dev/null 2>&1; then
    printf '%s' "$json" | jq -r '
      if type == "array" then
        .[] |
        (.width // 0) as $w | (.height // 0) as $h |
        [ (.name // ""),
          ($w | tostring),
          ($h | tostring),
          (([(.refreshRate // 0)] +
            [((.availableModes // [])[] |
              capture("^" + ($w | tostring) + "x" + ($h | tostring) + "@(?<hz>[0-9.]+)Hz$").hz |
              tonumber?)] +
            [0]) | max * 100 | round / 100 | tostring),
          ((.x // 0) | tostring),
          ((.y // 0) | tostring),
          ((.scale // 1) | tostring),
          (if .focused then "1" else "0" end),
          (if .disabled then "1" else "0" end)
        ] | @tsv
      else error("not an array") end
    ' 2>/dev/null
    return $?
  fi
  return 2
}

parsed_monitors=""
hyprctl_bin="$(find_hyprctl 2>/dev/null || true)"

if [[ -n "$hyprctl_bin" ]]; then
  candidate_sigs=()
  if [[ -n "${HYPRLAND_INSTANCE_SIGNATURE:-}" ]]; then
    candidate_sigs+=("$HYPRLAND_INSTANCE_SIGNATURE")
  fi

  # Collect instance directories from runtime dirs, newest first.
  while IFS= read -r sig; do
    [[ -n "$sig" ]] || continue
    already=0
    for ((i = 0; i < ${#candidate_sigs[@]}; i++)); do
      if [[ "${candidate_sigs[$i]}" == "$sig" ]]; then
        already=1
        break
      fi
    done
    if [[ "$already" -eq 0 ]]; then
      candidate_sigs+=("$sig")
    fi
  done < <(
    uid="$(id -u)"
    for root in "/run/user/${uid}" "${XDG_RUNTIME_DIR:-}" "${XDG_RUNTIME_DIR:-/run/user/${uid}}"; do
      [[ -n "$root" && -d "${root}/hypr" ]] || continue
      find "${root}/hypr" -mindepth 1 -maxdepth 1 -type d -printf '%T@ %f\n' 2>/dev/null || true
    done | sort -rn | awk '!seen[$2]++ { print $2 }'
  )

  for sig in "${candidate_sigs[@]}"; do
    json="$(query_hypr_monitors "$hyprctl_bin" "$sig" || true)"
    [[ -n "$json" ]] || continue
    if parsed_monitors="$(parse_hypr_monitors "$json")" && [[ -n "$parsed_monitors" ]]; then
      monitors_source="hyprctl"
      hypr_sig_used="$sig"
      break
    fi
    parsed_monitors=""
  done
fi

if [[ "$monitors_source" == "hyprctl" ]]; then
  while IFS=$'\t' read -r name w h rate x y scale focused disabled; do
    [[ -n "$name" ]] || continue
    [[ "$disabled" == "1" ]] && continue
    [[ "$w" =~ ^[0-9]+$ && "$h" =~ ^[0-9]+$ ]] || continue
    [[ -n "$scale" ]] || scale="1"
    mode="${w}x${h}"
    if [[ -n "$rate" && "$rate" != "0" ]]; then
      mode="${mode}@${rate}"
    fi
    pos="${x}x${y}"
    ename="$(lua_escape "$name")"
    monitor_lines+=("hl.monitor({ output = \"${ename}\", mode = \"${mode}\", position = \"${pos}\", scale = ${scale} })")
    if [[ -z "$primary_name" || ( "$focused" == "1" && "$primary_from_focus" -eq 0 ) ]]; then
      primary_name="$name"
      primary_width="$w"
      primary_height="$h"
      primary_refresh="$rate"
      primary_scale="$scale"
      if [[ "$focused" == "1" ]]; then
        primary_from_focus=1
      fi
    fi
  done <<< "$parsed_monitors"
fi

sysfs_add_monitors() {
  local require_enabled="$1"
  local status_file connector_dir connector status enabled mode_file mode
  for status_file in /sys/class/drm/card[0-9]*-*/status; do
    [[ -r "$status_file" ]] || continue
    connector_dir="$(dirname "$status_file")"
    connector="$(basename "$connector_dir")"
    connector="${connector#card*-}"
    [[ "$connector" == Writeback* ]] && continue
    status="$(cat "$status_file" 2>/dev/null || true)"
    [[ "$status" == "connected" ]] || continue
    enabled=""
    [[ -r "$connector_dir/enabled" ]] && enabled="$(cat "$connector_dir/enabled" 2>/dev/null || true)"
    if [[ "$require_enabled" -eq 1 && "$enabled" != "enabled" ]]; then
      continue
    fi
    mode=""
    mode_file="$connector_dir/modes"
    if [[ -r "$mode_file" ]]; then
      mode="$(head -n1 "$mode_file" 2>/dev/null || true)"
    fi
    if [[ ! "$mode" =~ ^[0-9]+x[0-9]+ ]]; then
      mode="preferred"
    fi
    connector="$(lua_escape "$connector")"
    # sysfs modes carry no refresh rate; let Hyprland use the EDID preferred mode.
    monitor_lines+=("hl.monitor({ output = \"${connector}\", mode = \"preferred\", position = \"auto\", scale = \"auto\" })")
    if [[ -z "$primary_name" ]]; then
      primary_name="$(printf '%s' "$connector" | sed 's/\\//g')"
      if [[ "$mode" =~ ^([0-9]+)x([0-9]+) ]]; then
        primary_width="${BASH_REMATCH[1]}"
        primary_height="${BASH_REMATCH[2]}"
      else
        primary_width="0"
        primary_height="0"
      fi
      primary_refresh="0"
      primary_scale="1"
    fi
  done
}

if [[ "$monitors_source" != "hyprctl" ]]; then
  monitors_source="sysfs"
  sysfs_add_monitors 1
  if [[ ${#monitor_lines[@]} -eq 0 ]]; then
    sysfs_add_monitors 0
  fi
fi

if [[ ${#monitor_lines[@]} -eq 0 ]]; then
  monitors_source="fallback"
  monitor_lines+=("hl.monitor({ output = \"\", mode = \"preferred\", position = \"auto\", scale = \"auto\" })")
  primary_width="0"
  primary_height="0"
  primary_refresh="0"
  primary_scale="1"
fi

# ── Temperature sensors ──────────────────────────────────────────────────────

thermal_fallback=""
if [[ -r /sys/class/thermal/thermal_zone0/temp ]]; then
  thermal_fallback="/sys/class/thermal/thermal_zone0/temp"
fi

cpu_temp_file=""
for wanted in k10temp coretemp zenpower; do
  found=0
  for hw in /sys/class/hwmon/hwmon*; do
    [[ -r "$hw/name" && -r "$hw/temp1_input" ]] || continue
    hname="$(cat "$hw/name" 2>/dev/null || true)"
    if [[ "$hname" == "$wanted" ]]; then
      cpu_temp_file="${hw}/temp1_input"
      found=1
      break
    fi
  done
  if [[ "$found" -eq 1 ]]; then
    break
  fi
done
if [[ -z "$cpu_temp_file" && -n "$thermal_fallback" ]]; then
  cpu_temp_file="$thermal_fallback"
fi

gpu_temp_file=""
gpu_sensor_names=(amdgpu)
if [[ "$gpu_vendor" == "NVIDIA" ]]; then
  gpu_sensor_names=(nvidia nouveau amdgpu)
fi
for wanted in "${gpu_sensor_names[@]}"; do
  found=0
  for hw in /sys/class/hwmon/hwmon*; do
    [[ -r "$hw/name" && -r "$hw/temp1_input" ]] || continue
    hname="$(cat "$hw/name" 2>/dev/null || true)"
    if [[ "$hname" == "$wanted" ]]; then
      gpu_temp_file="${hw}/temp1_input"
      found=1
      break
    fi
  done
  if [[ "$found" -eq 1 ]]; then
    break
  fi
done
if [[ -z "$gpu_temp_file" && -n "$thermal_fallback" ]]; then
  gpu_temp_file="$thermal_fallback"
fi

read_temp() {
  local file="$1"
  local raw
  if [[ -z "$file" || ! -r "$file" ]]; then
    return 0
  fi
  raw="$(cat "$file" 2>/dev/null || true)"
  if [[ "$raw" =~ ^-?[0-9]+$ ]]; then
    printf '%d.%d' $((raw / 1000)) $(( (raw % 1000) / 100 ))
  fi
}

cpu_temp_now="$(read_temp "$cpu_temp_file")"
gpu_temp_now="$(read_temp "$gpu_temp_file")"

# ── Write runtime files ──────────────────────────────────────────────────────

{
  printf '%s\n' "-- Generated by detect-hardware.sh"
  case "$gpu_vendor" in
    AMD)
      printf 'hl.env("LIBVA_DRIVER_NAME", "%s")\n' "$(lua_escape "$libva_driver_name")"
      printf 'hl.env("AMD_VULKAN_ICD", "%s")\n' "RADV"
      ;;
    NVIDIA)
      printf 'hl.env("LIBVA_DRIVER_NAME", "%s")\n' "$(lua_escape "$libva_driver_name")"
      printf 'hl.env("__GLX_VENDOR_LIBRARY_NAME", "%s")\n' "nvidia"
      ;;
    Intel)
      if [[ -n "$libva_driver_name" ]]; then
        printf 'hl.env("LIBVA_DRIVER_NAME", "%s")\n' "$(lua_escape "$libva_driver_name")"
      fi
      ;;
    *)
      ;;
  esac
} > "$HARDWARE_LUA"

printf '%s\n' "${monitor_lines[@]}" > "$MONITORS_LUA"

{
  printf '%s\n' "# Generated by detect-hardware.sh"
  printf 'MKHMT_GPU_VENDOR=%q\n' "$gpu_vendor"
  printf 'MKHMT_GPU_MODEL=%q\n' "$gpu_model"
  printf 'MKHMT_GPU_DRIVER=%q\n' "$gpu_driver"
  printf 'MKHMT_GPU_VENDOR_ID=%q\n' "$gpu_vendor_id"
  printf 'MKHMT_GPU_DEVICE_ID=%q\n' "$gpu_device_id"
  printf 'MKHMT_GPU_PCI_SLOT=%q\n' "$gpu_pci_slot"
  printf 'MKHMT_RENDER_NODE=%q\n' "$render_node"
  printf 'MKHMT_HWDEC=%q\n' "$hwdec"
  printf 'MKHMT_VAAPI_ENCODER=%q\n' "$vaapi_encoder"
  printf 'MKHMT_VAAPI_DEVICE=%q\n' "$vaapi_device"
  printf 'MKHMT_LIBVA_DRIVER_NAME=%q\n' "$libva_driver_name"
  printf 'MKHMT_PRIMARY_MONITOR=%q\n' "$primary_name"
  printf 'MKHMT_PRIMARY_WIDTH=%q\n' "$primary_width"
  printf 'MKHMT_PRIMARY_HEIGHT=%q\n' "$primary_height"
  printf 'MKHMT_PRIMARY_REFRESH=%q\n' "$primary_refresh"
  printf 'MKHMT_PRIMARY_SCALE=%q\n' "$primary_scale"
  printf 'MKHMT_CPU_TEMP_FILE=%q\n' "$cpu_temp_file"
  printf 'MKHMT_GPU_TEMP_FILE=%q\n' "$gpu_temp_file"
  printf 'MKHMT_CPU_TEMP=%q\n' "$cpu_temp_now"
  printf 'MKHMT_GPU_TEMP=%q\n' "$gpu_temp_now"
  printf 'MKHMT_HYPRLAND_SIGNATURE=%q\n' "$hypr_sig_used"
  printf 'MKHMT_MONITORS_SOURCE=%q\n' "$monitors_source"
} > "$HARDWARE_ENV"

# ── Report ───────────────────────────────────────────────────────────────────

printf 'Hardware detection report\n'
printf '  GPU:              %s — %s\n' "$gpu_vendor" "$gpu_model"
printf '  Driver:           %s\n' "$gpu_driver"
printf '  PCI ID:           %s:%s\n' "${gpu_vendor_id:-?}" "${gpu_device_id:-?}"
printf '  Render node:      %s\n' "${render_node:-none}"
printf '  LIBVA driver:     %s\n' "${libva_driver_name:-none}"
if [[ "$gpu_vendor" == "AMD" ]]; then
  printf '  Vulkan ICD:       AMD_VULKAN_ICD=RADV\n'
elif [[ "$gpu_vendor" == "NVIDIA" ]]; then
  printf '  GLX vendor:       __GLX_VENDOR_LIBRARY_NAME=nvidia\n'
fi
printf '  VAAPI:            %s (H264 encode: %s, HEVC encode: %s)\n' \
  "$([[ "$vaapi_vld" -eq 1 ]] && echo yes || echo no)" \
  "$([[ "$vaapi_h264_enc" -eq 1 ]] && echo yes || echo no)" \
  "$([[ "$vaapi_hevc_enc" -eq 1 ]] && echo yes || echo no)"
printf '  hwdec:            %s\n' "$hwdec"
printf '  Encoder:          %s\n' "$vaapi_encoder"
printf '  Monitors (%s):\n' "$monitors_source"
for line in "${monitor_lines[@]}"; do
  printf '    %s\n' "$line"
done
printf '  Primary monitor:  %s (%sx%s@%s, scale %s)\n' \
  "${primary_name:-none}" "${primary_width:-0}" "${primary_height:-0}" \
  "${primary_refresh:-0}" "${primary_scale:-1}"
printf '  CPU temp sensor:  %s%s\n' "${cpu_temp_file:-none}" \
  "${cpu_temp_now:+ (${cpu_temp_now} °C)}"
printf '  GPU temp sensor:  %s%s\n' "${gpu_temp_file:-none}" \
  "${gpu_temp_now:+ (${gpu_temp_now} °C)}"
printf '  Generated files:\n'
printf '    %s\n' "$HARDWARE_LUA" "$MONITORS_LUA" "$HARDWARE_ENV"

exit 0
