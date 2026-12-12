pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import qs.components
import qs.services

// Popup menu. Fills its parent so a click anywhere else closes it.
MouseArea {
    id: root

    property var entries: []
    property real menuX
    property real menuY

    function popup(x: real, y: real, items: var): void {
        entries = items;
        menuX = x;
        menuY = y;
        visible = true;
    }

    anchors.fill: parent
    visible: false
    acceptedButtons: Qt.AllButtons
    onPressed: visible = false
    onWheel: visible = false

    StyledRect {
        x: Math.max(0, Math.min(root.menuX, root.width - width))
        y: Math.max(0, Math.min(root.menuY, root.height - height))
        implicitWidth: 310
        implicitHeight: Math.min(column.implicitHeight + Tokens.padding.small * 2, root.height)

        radius: Tokens.rounding.medium
        color: Colours.palette.m3surfaceContainerHighest
        clip: true

        MouseArea {
            anchors.fill: parent
        }

        Flickable {
            anchors.fill: parent
            anchors.margins: Tokens.padding.small
            contentHeight: column.implicitHeight
            boundsBehavior: Flickable.StopAtBounds

            ColumnLayout {
                id: column

                width: parent.width
                spacing: 0

                Repeater {
                    model: root.entries

                    StyledRect {
                        id: entry

                        required property var modelData

                        Layout.fillWidth: true
                        implicitHeight: row.implicitHeight + Tokens.padding.small * 2
                        radius: Tokens.rounding.small

                        StateLayer {
                            onClicked: {
                                root.visible = false;
                                entry.modelData.action();
                            }
                        }

                        RowLayout {
                            id: row

                            anchors.fill: parent
                            anchors.margins: Tokens.padding.small
                            spacing: Tokens.spacing.medium

                            MaterialIcon {
                                text: entry.modelData.icon
                            }

                            StyledText {
                                Layout.fillWidth: true
                                text: entry.modelData.label
                                elide: Text.ElideMiddle
                            }

                            StyledText {
                                text: entry.modelData.keys ?? ""
                                color: Colours.palette.m3outline
                            }
                        }
                    }
                }
            }
        }
    }
}
