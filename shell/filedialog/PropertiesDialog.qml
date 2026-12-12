pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import qs.components
import qs.services

MouseArea {
    id: root

    property var rows: []

    signal closed

    function show(paths: var): void {
        rows = [];
        visible = true;
        keys.forceActiveFocus();
        query.run(["props", ...paths]);
    }

    function hide(): void {
        query.stop();
        visible = false;
        closed();
    }

    anchors.fill: parent
    visible: false
    acceptedButtons: Qt.AllButtons
    onPressed: hide()

    Query {
        id: query

        onMessage: data => root.rows = data.rows
    }

    Item {
        id: keys

        Keys.onEscapePressed: root.hide()
        Keys.onReturnPressed: root.hide()
    }

    StyledRect {
        anchors.centerIn: parent
        implicitWidth: Math.min(520, root.width - Tokens.padding.medium * 2)
        implicitHeight: column.implicitHeight + Tokens.padding.large * 2

        radius: Tokens.rounding.large
        color: Colours.palette.m3surfaceContainerHighest

        MouseArea {
            anchors.fill: parent
        }

        ColumnLayout {
            id: column

            anchors.fill: parent
            anchors.margins: Tokens.padding.large
            spacing: Tokens.spacing.small

            StyledText {
                text: "Properties"
                font: Tokens.font.body.builders.large.weight(Font.Bold).build()
            }

            Repeater {
                model: root.rows

                RowLayout {
                    id: row

                    required property var modelData

                    Layout.fillWidth: true
                    spacing: Tokens.spacing.medium

                    StyledText {
                        Layout.preferredWidth: 100
                        Layout.alignment: Qt.AlignTop
                        text: row.modelData[0]
                        color: Colours.palette.m3outline
                    }

                    StyledText {
                        Layout.fillWidth: true
                        text: row.modelData[1]
                        wrapMode: Text.WrapAnywhere
                    }
                }
            }

            ToolButton {
                Layout.alignment: Qt.AlignRight
                label: "Close"
                onActivated: root.hide()
            }
        }
    }
}
