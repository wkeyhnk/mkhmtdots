import Quickshell
import QtQuick
import "../../config"
import "../../services"

// Bar icon that toggles the wallpaper picker overlay via shared visibility state.
Text {
    id: root

    height: Appearance.icon.size
    verticalAlignment: Text.AlignVCenter
    text: "󰸉"
    color: (hover.hovered || Visibilities.wallpaperPicker) ? Colours.primary : Colours.subtext
    font.family: Appearance.font.family
    font.pixelSize: Appearance.icon.size

    Behavior on color { ColorAnimation { duration: Appearance.anim.durationFast } }

    HoverHandler { id: hover; cursorShape: Qt.PointingHandCursor }
    TapHandler { onTapped: Visibilities.wallpaperPicker = !Visibilities.wallpaperPicker }
}
