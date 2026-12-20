import Quickshell
import Quickshell.Wayland
import Quickshell.Hyprland
import Quickshell.Io
import QtQuick
import Qt.labs.folderlistmodel
import "../../config"
import "../../services"

PanelWindow {
    id: picker

    readonly property bool open: Visibilities.wallpaperPicker
    property bool render: false
    property bool shown: false

    // 0 = static wallpapers, 1 = live wallpapers
    property int tab: 0
    property bool thumbStarted: false
    property int thumbGen: 0

    readonly property string home: Quickshell.env("HOME")
    readonly property string wallpapersFolderUrl: "file://" + home + "/.config/wallpapers"
    readonly property string liveFolderUrl: "file://" + home + "/.config/wallpapers/live"

    anchors { top: true; bottom: true; left: true; right: true }
    exclusiveZone: -1
    color: "transparent"
    visible: render

    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: open ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None

    onOpenChanged: {
        if (open) {
            closeT.stop();
            render = true;
            showT.restart();
            if (tab === 1)
                startLiveThumbs();
        } else {
            shown = false;
            showT.stop();
            closeT.restart();
            tab = 0;
            thumbStarted = false;
        }
    }
    onTabChanged: {
        if (tab === 1)
            startLiveThumbs();
    }
    Timer { id: showT; interval: 16; onTriggered: picker.shown = true }
    Timer { id: closeT; interval: 320; onTriggered: picker.render = false }

    function startLiveThumbs() {
        if (picker.thumbStarted || thumbsProc.running)
            return;
        picker.thumbStarted = true;
        thumbsProc.running = true;
    }

    // Generate live-wallpaper posters once per picker open / live-tab activation.
    Process {
        id: thumbsProc
        command: ["bash", "-c",
            'if [ -x "$HOME/.config/hypr/scripts/wallpapers/live-thumb.sh" ]; then "$HOME/.config/hypr/scripts/wallpapers/live-thumb.sh" >/dev/null 2>&1 || true; fi']
        onExited: {
            picker.thumbGen++;
        }
    }

    GlobalShortcut {
        name: "wallpaper"
        description: "Toggle wallpaper picker"
        onPressed: Visibilities.wallpaperPicker = !Visibilities.wallpaperPicker
    }

    Item {
        anchors.fill: parent
        focus: picker.open
        Keys.onEscapePressed: Visibilities.wallpaperPicker = false

        // dim + click-away to close
        Rectangle {
            anchors.fill: parent
            color: Colours.shadow
            opacity: picker.shown ? 0.5 : 0
            Behavior on opacity { NumberAnimation { duration: 250; easing.type: Easing.OutCubic } }
            MouseArea { anchors.fill: parent; onClicked: Visibilities.wallpaperPicker = false }
        }

        Rectangle {
            id: panel
            anchors.centerIn: parent
            width: Math.min(parent.width - 140, 1120)
            height: Math.min(parent.height - 140, 720)
            radius: Appearance.radius.large
            color: Colours.surface

            opacity: picker.shown ? 1 : 0
            scale: picker.shown ? 1 : 0.95
            Behavior on opacity { NumberAnimation { duration: 250; easing.type: Easing.OutCubic } }
            Behavior on scale {
                NumberAnimation {
                    duration: Appearance.anim.durations.expressiveDefaultSpatial
                    easing.type: Easing.BezierSpline
                    easing.bezierCurve: Appearance.anim.curves.expressiveDefaultSpatial
                }
            }

            // swallow clicks on empty panel area (so they don't close the picker)
            MouseArea { anchors.fill: parent }

            Item {
                anchors.fill: parent
                anchors.margins: Appearance.spacing.large + 8

                Text {
                    id: title
                    anchors.top: parent.top
                    anchors.left: parent.left
                    text: I18n.s.wallpapers
                    color: Colours.text
                    font.family: Appearance.font.family
                    font.pixelSize: Appearance.font.sizeLarge
                    font.bold: true
                }

                Row {
                    id: tabRow
                    anchors.top: title.bottom
                    anchors.topMargin: Appearance.spacing.normal
                    anchors.left: parent.left
                    spacing: Appearance.spacing.small

                    // ── Static wallpapers tab ──
                    Rectangle {
                        id: staticTab
                        readonly property bool active: picker.tab === 0
                        width: staticTabText.implicitWidth + Appearance.spacing.large * 2
                        height: staticTabText.implicitHeight + Appearance.spacing.small * 2
                        radius: Appearance.radius.full
                        color: active ? Colours.primary
                                      : (staticTabHover.hovered ? Colours.surfaceVariant : Colours.surfaceContainer)
                        Behavior on color { ColorAnimation { duration: Appearance.anim.durationFast } }

                        Text {
                            id: staticTabText
                            anchors.centerIn: parent
                            text: I18n.s.staticWallpapers
                            color: staticTab.active ? Colours.primaryText : Colours.subtext
                            font.family: Appearance.font.family
                            font.pixelSize: Appearance.font.size
                            font.bold: staticTab.active
                        }
                        HoverHandler { id: staticTabHover; cursorShape: Qt.PointingHandCursor }
                        TapHandler { onTapped: picker.tab = 0 }
                    }

                    // ── Live wallpapers tab ──
                    Rectangle {
                        id: liveTab
                        readonly property bool active: picker.tab === 1
                        width: liveTabText.implicitWidth + Appearance.spacing.large * 2
                        height: liveTabText.implicitHeight + Appearance.spacing.small * 2
                        radius: Appearance.radius.full
                        color: active ? Colours.primary
                                      : (liveTabHover.hovered ? Colours.surfaceVariant : Colours.surfaceContainer)
                        Behavior on color { ColorAnimation { duration: Appearance.anim.durationFast } }

                        Text {
                            id: liveTabText
                            anchors.centerIn: parent
                            text: I18n.s.liveWallpapers
                            color: liveTab.active ? Colours.primaryText : Colours.subtext
                            font.family: Appearance.font.family
                            font.pixelSize: Appearance.font.size
                            font.bold: liveTab.active
                        }
                        HoverHandler { id: liveTabHover; cursorShape: Qt.PointingHandCursor }
                        TapHandler { onTapped: picker.tab = 1 }
                    }
                }

                Item {
                    id: contentArea
                    anchors.top: tabRow.bottom
                    anchors.topMargin: Appearance.spacing.normal
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.bottom: parent.bottom

                    // ── Static wallpapers grid ──
                    GridView {
                        id: staticGrid
                        anchors.fill: parent
                        visible: picker.tab === 0
                        clip: true
                        cellWidth: Math.floor(width / 4)
                        cellHeight: Math.floor(cellWidth * 9 / 16) + Appearance.spacing.normal
                        cacheBuffer: cellHeight * 4

                        model: FolderListModel {
                            id: staticModel
                            folder: picker.wallpapersFolderUrl
                            nameFilters: ["*.jpg", "*.jpeg", "*.png", "*.gif", "*.webp"]
                            caseSensitive: false
                            showDirs: false
                            sortField: FolderListModel.Name
                        }

                        delegate: Item {
                            id: cell
                            required property string fileName
                            readonly property string filePath: picker.home + "/.config/wallpapers/" + cell.fileName
                            width: staticGrid.cellWidth
                            height: staticGrid.cellHeight

                            Rectangle {
                                anchors.fill: parent
                                anchors.margins: Appearance.spacing.small
                                radius: Appearance.radius.normal
                                color: Colours.surfaceContainer
                                clip: true
                                border.width: thumbHover.hovered ? 3 : 0
                                border.color: Colours.primary

                                Behavior on border.width { NumberAnimation { duration: Appearance.anim.durationFast } }

                                Image {
                                    anchors.fill: parent
                                    source: "file://" + cell.filePath
                                    fillMode: Image.PreserveAspectCrop
                                    asynchronous: true
                                    cache: false
                                    sourceSize.width: 400
                                    sourceSize.height: 230
                                }

                                // filename label on hover
                                Rectangle {
                                    anchors.bottom: parent.bottom
                                    width: parent.width
                                    height: nameLabel.implicitHeight + Appearance.spacing.small
                                    color: Colours.shadow
                                    opacity: thumbHover.hovered ? 0.7 : 0
                                    Behavior on opacity { NumberAnimation { duration: Appearance.anim.durationFast } }
                                    Text {
                                        id: nameLabel
                                        anchors.centerIn: parent
                                        width: parent.width - Appearance.spacing.normal
                                        text: cell.fileName
                                        elide: Text.ElideRight
                                        horizontalAlignment: Text.AlignHCenter
                                        color: "#ffffff"
                                        font.family: Appearance.font.family
                                        font.pixelSize: Appearance.font.sizeSmall
                                    }
                                }

                                HoverHandler { id: thumbHover; cursorShape: Qt.PointingHandCursor }
                                TapHandler {
                                    onTapped: {
                                        Quickshell.execDetached(["bash",
                                            picker.home + "/.config/hypr/scripts/wallpapers/set.sh",
                                            cell.filePath]);
                                        Visibilities.wallpaperPicker = false;
                                    }
                                }
                            }
                        }
                    }

                    // ── Live wallpapers grid ──
                    GridView {
                        id: liveGrid
                        anchors.fill: parent
                        visible: picker.tab === 1
                        clip: true
                        cellWidth: Math.floor(width / 4)
                        cellHeight: Math.floor(cellWidth * 9 / 16) + Appearance.spacing.normal
                        cacheBuffer: cellHeight * 4

                        model: FolderListModel {
                            id: liveModel
                            folder: picker.liveFolderUrl
                            nameFilters: ["*.mp4", "*.webm", "*.mkv", "*.mov", "*.m4v", "*.avi"]
                            caseSensitive: false
                            showDirs: false
                            sortField: FolderListModel.Name
                        }

                        delegate: Item {
                            id: liveCell
                            required property string fileName
                            required property string filePath
                            property bool initialized: false
                            property int posterCandidate: 0
                            width: liveGrid.cellWidth
                            height: liveGrid.cellHeight

                            function posterUrlFor(index) {
                                if (index === 0) {
                                    const p = liveCell.filePath;
                                    const dot = p.lastIndexOf(".");
                                    const base = dot > 0 ? p.substring(0, dot) : p;
                                    return "file://" + base + ".jpg";
                                }
                                if (index === 1) {
                                    const n = liveCell.fileName;
                                    const dot = n.lastIndexOf(".");
                                    const base = dot > 0 ? n.substring(0, dot) : n;
                                    return "file://" + picker.home + "/.cache/mkhmtdots/live-thumbs/" + base + ".jpg";
                                }
                                return "";
                            }

                            function tryPoster() {
                                if (!liveCell.initialized)
                                    return;
                                if (liveCell.posterCandidate >= 2) {
                                    posterImg.source = "";
                                    return;
                                }
                                posterImg.source = liveCell.posterUrlFor(liveCell.posterCandidate);
                            }

                            function refreshPoster() {
                                if (!liveCell.initialized)
                                    return;
                                liveCell.posterCandidate = 0;
                                posterImg.source = "";
                                liveCell.tryPoster();
                            }

                            Component.onCompleted: {
                                liveCell.initialized = true;
                                liveCell.refreshPoster();
                            }
                            onFilePathChanged: if (liveCell.initialized) liveCell.refreshPoster()
                            onFileNameChanged: if (liveCell.initialized) liveCell.refreshPoster()

                            Connections {
                                target: picker
                                function onThumbGenChanged() {
                                    if (liveCell.initialized)
                                        liveCell.refreshPoster();
                                }
                            }

                            Rectangle {
                                anchors.fill: parent
                                anchors.margins: Appearance.spacing.small
                                radius: Appearance.radius.normal
                                color: Colours.surfaceContainer
                                clip: true
                                border.width: liveHover.hovered ? 3 : 0
                                border.color: Colours.primary

                                Behavior on border.width { NumberAnimation { duration: Appearance.anim.durationFast } }

                                // Dark fallback tile (visible until a poster loads).
                                Rectangle {
                                    anchors.fill: parent
                                    color: Colours.background

                                    Text {
                                        anchors.centerIn: parent
                                        anchors.verticalCenterOffset: -Appearance.spacing.normal
                                        text: "▶"
                                        color: Colours.subtext
                                        font.family: Appearance.font.family
                                        font.pixelSize: Appearance.font.sizeLarge * 2
                                    }
                                }

                                Image {
                                    id: posterImg
                                    anchors.fill: parent
                                    source: ""
                                    fillMode: Image.PreserveAspectCrop
                                    asynchronous: true
                                    cache: false
                                    sourceSize.width: 400
                                    sourceSize.height: 230
                                    visible: status === Image.Ready
                                    onStatusChanged: {
                                        if (status === Image.Error) {
                                            if (liveCell.posterCandidate < 1) {
                                                liveCell.posterCandidate++;
                                                liveCell.tryPoster();
                                            } else {
                                                posterImg.source = "";
                                            }
                                        }
                                    }
                                }

                                // filename label (always visible on live tiles)
                                Rectangle {
                                    anchors.bottom: parent.bottom
                                    width: parent.width
                                    height: liveNameLabel.implicitHeight + Appearance.spacing.small
                                    color: Colours.shadow
                                    opacity: 0.75
                                    Text {
                                        id: liveNameLabel
                                        anchors.centerIn: parent
                                        width: parent.width - Appearance.spacing.normal
                                        text: liveCell.fileName
                                        elide: Text.ElideRight
                                        horizontalAlignment: Text.AlignHCenter
                                        color: Colours.text
                                        font.family: Appearance.font.family
                                        font.pixelSize: Appearance.font.sizeSmall
                                    }
                                }

                                // LIVE badge
                                Rectangle {
                                    anchors.top: parent.top
                                    anchors.left: parent.left
                                    anchors.margins: Appearance.spacing.small
                                    height: liveBadgeText.implicitHeight + 4
                                    width: liveBadgeText.implicitWidth + 12
                                    radius: Appearance.radius.small
                                    color: Colours.primary

                                    Text {
                                        id: liveBadgeText
                                        anchors.centerIn: parent
                                        text: I18n.s.liveBadge
                                        color: Colours.primaryText
                                        font.family: Appearance.font.family
                                        font.pixelSize: Appearance.font.sizeSmall
                                        font.bold: true
                                    }
                                }

                                HoverHandler { id: liveHover; cursorShape: Qt.PointingHandCursor }
                                TapHandler {
                                    onTapped: {
                                        Quickshell.execDetached(["bash",
                                            picker.home + "/.config/hypr/scripts/wallpapers/set.sh",
                                            liveCell.filePath]);
                                        Visibilities.wallpaperPicker = false;
                                    }
                                }
                            }
                        }
                    }

                    Text {
                        anchors.centerIn: parent
                        visible: picker.tab === 1 && liveModel.count === 0
                        text: I18n.s.noLiveWallpapers
                        color: Colours.subtext
                        font.family: Appearance.font.family
                        font.pixelSize: Appearance.font.size
                    }
                }
            }
        }
    }
}
