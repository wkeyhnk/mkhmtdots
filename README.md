# mkhmtdots

Hyprland-дотфайлы для `~/.config`: оболочка на Quickshell, темизация через matugen и pywal, живые обои на mpvpaper. Основа — [mkhmtolzhas/mkhmtdots](https://github.com/mkhmtolzhas/mkhmtdots).

## Установка

```bash
git clone https://github.com/wkeyhnk/mkhmtdots
cd mkhmtdots
./install.sh
```

Зависимости Arch:

```bash
sudo pacman -S hyprland hypridle quickshell matugen rofi mako hyprlock hyprpolkitagent \
  hyprshot neovim ttf-jetbrains-mono-nerd kitty btop cava fastfetch \
  brightnessctl playerctl cliphist wl-clipboard networkmanager thunar \
  awww mpvpaper ffmpeg grim slurp wf-recorder
yay -S python-pywal16 python-pywalfox
```

Shell — bash.

`./install.sh` копирует только управляемые каталоги репозитория и по умолчанию делает бэкап существующих файлов в `~/.config-backups/`. `--no-backup` отключает бэкап, `--no-theme` пропускает генерацию matugen, `--no-p10k` не копирует `.p10k.zsh`, `--delete` удаляет в управляемых каталогах лишние файлы, которых нет в репозитории.

## Автоопределение оборудования

`.config/hypr/scripts/detect-hardware.sh` запускается установщиком, определяет GPU, драйвер, render-node, VAAPI-кодеки, мониторы и датчики температуры и сам подставляет нужные переменные окружения и параметры в runtime-конфиги:

- `.config/hypr/configs/hardware.generated.lua`
- `.config/hypr/configs/monitors.generated.lua`
- `.config/hypr/scripts/hardware.env`

При смене железа перезапусти скрипт вручную. Сгенерированные файлы в `.gitignore`.

## Темизация: matugen и pywal

matugen остаётся основным источником цветов для Quickshell, kitty, rofi, mako, Hyprland и nvim: цвета пересчитываются при смене обоев.

pywal используется для Firefox (pywalfox), Discord и fastfetch и вызывается безопасно:

```bash
wal -i <источник> -n -s -t
pywalfox update   # после смены обоев
```

`-n -s -t` не трогает X11-обои и настройки терминала. Для видео pywal получает кадр, извлечённый через `ffmpeg`. Discord: готовый `~/.cache/wal/discord.css` и цвета для модов; официальный клиент не модифицируется.

`~/.local/bin/fastfetch` — обёртка для штатного fastfetch: при каждом запуске берёт цвета из `~/.cache/wal/colors.json` и передаёт их флагами, раскладка и логотип остаются дефолтными. Установщик кладёт её в `~/.local/bin`.

## Живые обои (LIVE)

Видеообои лежат в `~/.config/wallpapers/live/` (mp4, webm, mkv, mov). В пикере обоев есть отдельная вкладка «Живые обои» с бейджем `LIVE`, в баре — кнопка обоев.

- `set.sh` — установка статичных обоев и темизации (для видео сам вызывает `set-live.sh`).
- `set-live.sh` — запуск видео через mpvpaper с VAAPI/Vulkan, high-quality и deband, авто-пауза при полноэкранных окнах; ролики в репозитории нормализованы к 1920×1080.
- `restore.sh` — восстановление текущих обоев при входе.

Список видео и их лицензии — в `.config/wallpapers/live/CREDITS.md`.

## Бинды

Заданы в `.config/hypr/configs/keybinds.lua`.

| Комбинация | Действие |
|---|---|
| `Super+Q` | kitty |
| `Super+R` | rofi `-show drun` |
| `Super+C` | закрыть окно |
| `Super+F` | полноэкранный режим |
| `Super+V` | переключить floating |
| `Super+E` | thunar |
| `Super+P` | hyprshot `-m region` |
| `Super+W` | пикер обоев (обычные и LIVE) |
| `Super+B` | переключить положение бара по кругу |
| `Super+M` | выход из Hyprland |
| `Super+J` | togglesplit |
| `Super+стрелки` | фокус |
| `Super+1..0` / `Super+Shift+1..0` | воркспейсы / перенос окна |
| `Super+S` / `Super+Shift+S` | special-воркспейс / перенос окна туда |
| `Super+ЛКМ` / `Super+ПКМ` | drag / resize окна |
| `Super+колесо` | переключение воркспейсов |
| `XF86Audio*`, `XF86MonBrightness*` | громкость/микрофон, медиа-клавиши, яркость |

## Скриншоты

![Desktop](screenshots/desktop-neon.jpg)

![Original mkhmtdots](.config/screen/image.png)

## Управляемые каталоги

`btop`, `cava`, `hypr`, `keyboard`, `kitty`, `mako`, `matugen`, `nvim`, `quickshell`, `rofi`, `screen`, `wal`, `wallpapers`.

## Upstream

Основано на [mkhmtolzhas/mkhmtdots](https://github.com/mkhmtolzhas/mkhmtdots).
