#!/bin/bash
set -euo pipefail

WAL_COLORS="${HOME}/.config/keyboard/matugen-colors-rgb"
# По умолчанию color1 (можно запустить ./set-color-keyboard.sh 0 для color0)
COLOR_INDEX=${1:-1}

if [[ ! -f "$WAL_COLORS" ]]; then
  exit 0
fi

# color0 -> первая непустая строка, color1 -> вторая, и т.д.
TARGET_LINE=$((COLOR_INDEX + 1))
COLOR=$(awk -v tgt="$TARGET_LINE" 'NF{c++; if(c==tgt){print; exit}}' "$WAL_COLORS")

if [[ -z "$COLOR" ]]; then
  exit 0
fi

# matugen выдаёт hex (rrggbb) — конвертируем в r,g,b
HEX="${COLOR#\#}"
if [[ ! "$HEX" =~ ^[0-9a-fA-F]{6}$ ]]; then
  exit 0
fi
R=$((16#${HEX:0:2})); G=$((16#${HEX:2:2})); B=$((16#${HEX:4:2}))
RGB="${R},${G},${B}"

# Сделать 4 зоны одинаковыми
ARGS="${RGB},${RGB},${RGB},${RGB}"

# Найти бинарь legion-kb-rgb (PATH или ~/.config/keyboard/legion-kb-rgb)
CMD=$(command -v legion-kb-rgb || true)
if [[ -z "$CMD" ]]; then
  if [[ -x "${HOME}/.config/keyboard/legion-kb-rgb" ]]; then
    CMD="${HOME}/.config/keyboard/legion-kb-rgb"
  else
    # No keyboard backlight tool on this machine — nothing to do.
    exit 0
  fi
fi

# Применяем; отсутствие устройства или ошибка драйвера не должны ломать запуск.
if ! "$CMD" set -e Static -c "$ARGS" >/dev/null 2>&1; then
  exit 0
fi
