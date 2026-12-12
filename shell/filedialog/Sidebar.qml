pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Caelestia.Config
import Caelestia.I18n
import qs.components
import qs.services

StyledRect {
    id: root

    required property var dialog
    property var drives: []

    readonly property var places: [
        {name: "Home", icon: "home", path: dialog.home},
        {name: "Downloads", icon: "file_download", path: `${dialog.home}/Downloads`},
        {name: "Desktop", icon: "desktop_windows", path: `${dialog.home}/Desktop`},
        {name: "Documents", icon: "description", path: `${dialog.home}/Documents`},
        {name: "Music", icon: "music_note", path: `${dialog.home}/Music`},
        {name: "Pictures", icon: "image", path: `${dialog.home}/Pictures`},
        {name: "Videos", icon: "video_library", path: `${dialog.home}/Videos`},
        {name: "Trash", icon: "delete", path: "trash:"}
    ]

    function openDrive(drive: var): void {
        if (drive.mount !== "") {
            dialog.go(drive.mount);
            return;
        }
        mounter.command = ["udisksctl", "mount", "-b", drive.device];
        mounter.running = true;
    }

    implicitWidth: Sizes.sidebarWidth
    color: Colours.tPalette.m3surfaceContainer

    Query {
        id: query

        Component.onCompleted: run(["drives"])
        onMessage: data => {
            if (JSON.stringify(data.drives) !== JSON.stringify(root.drives))
                root.drives = data.drives;
        }
    }

    Timer {
        interval: 5000
        running: true
        repeat: true
        onTriggered: query.run(["drives"])
    }

    Process {
        id: mounter

        stdout: StdioCollector {
            onStreamFinished: {
                const match = text.match(/ at (.+?)\.?\n?$/);
                if (match) {
                    root.dialog.go(match[1]);
                    query.run(["drives"]);
                }
            }
        }
        stderr: StdioCollector {
            onStreamFinished: {
                if (text.trim() !== "")
                    FileOps.error = text.trim();
            }
        }
    }

    component Place: StyledRect {
        id: place

        property string name
        property string icon
        property bool selected

        signal activated

        Layout.fillWidth: true
        implicitHeight: placeInner.implicitHeight + Tokens.padding.medium * 2

        radius: Tokens.rounding.full
        color: Qt.alpha(Colours.palette.m3secondaryContainer, selected ? 1 : 0)

        StateLayer {
            color: place.selected ? Colours.palette.m3onSecondaryContainer : Colours.palette.m3onSurface
            onClicked: place.activated()
        }

        RowLayout {
            id: placeInner

            anchors.fill: parent
            anchors.margins: Tokens.padding.medium
            anchors.leftMargin: Tokens.padding.large
            anchors.rightMargin: Tokens.padding.large

            spacing: Tokens.spacing.medium

            MaterialIcon {
                text: place.icon
                color: place.selected ? Colours.palette.m3onSecondaryContainer : Colours.palette.m3onSurface
                fontStyle: Tokens.font.icon.medium
                fill: place.selected ? 1 : 0
            }

            StyledText {
                Layout.fillWidth: true
                text: place.name
                color: place.selected ? Colours.palette.m3onSecondaryContainer : Colours.palette.m3onSurface
                font: Tokens.font.body.small
                elide: Text.ElideRight
            }
        }
    }

    Flickable {
        anchors.fill: parent
        anchors.margins: Tokens.padding.medium
        contentHeight: inner.implicitHeight
        boundsBehavior: Flickable.StopAtBounds
        clip: true

        ColumnLayout {
            id: inner

            width: parent.width
            spacing: Tokens.spacing.extraSmall

            StyledText {
                Layout.alignment: Qt.AlignHCenter
                Layout.bottomMargin: Tokens.spacing.medium
                text: Tr.trCtx("Files", "file dialog sidebar heading")
                color: Colours.palette.m3onSurface
                font: Tokens.font.body.builders.large.weight(Font.Bold).build()
            }

            Repeater {
                model: root.places

                Place {
                    required property var modelData

                    name: modelData.name
                    icon: modelData.icon
                    selected: root.dialog.path === modelData.path
                    onActivated: root.dialog.go(modelData.path)
                }
            }

            StyledText {
                Layout.topMargin: Tokens.spacing.medium
                Layout.leftMargin: Tokens.padding.large
                text: "Drives"
                color: Colours.palette.m3outline
                font: Tokens.font.body.small
            }

            Repeater {
                model: root.drives

                Place {
                    required property var modelData

                    name: modelData.mount === "" ? `${modelData.name} (not mounted)` : modelData.name
                    icon: modelData.mount === "" ? "hard_drive_2" : "hard_drive"
                    selected: root.dialog.path === modelData.mount
                    onActivated: root.openDrive(modelData)
                }
            }
        }
    }
}
