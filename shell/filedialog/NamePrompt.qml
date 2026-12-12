import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import qs.components
import qs.services

// Modal prompt: a text input (ask) or a yes/no question (confirm).
MouseArea {
    id: root

    property string heading
    property var callback
    property bool textual

    signal closed

    function ask(title: string, initial: string, done: var): void {
        heading = title;
        callback = done;
        textual = true;
        input.text = initial;
        visible = true;
        input.forceActiveFocus();
        const dot = initial.lastIndexOf(".");
        input.select(0, dot > 0 ? dot : initial.length);
    }

    function confirm(title: string, done: var): void {
        heading = title;
        callback = done;
        textual = false;
        visible = true;
        keys.forceActiveFocus();
    }

    function finish(accept: bool): void {
        visible = false;
        if (accept && (!textual || input.text !== ""))
            callback(input.text);
        closed();
    }

    anchors.fill: parent
    visible: false
    acceptedButtons: Qt.AllButtons
    onPressed: finish(false)

    Item {
        id: keys

        Keys.onReturnPressed: root.finish(true)
        Keys.onEscapePressed: root.finish(false)
    }

    StyledRect {
        anchors.centerIn: parent
        implicitWidth: Math.min(420, root.width - Tokens.padding.medium * 2)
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
            spacing: Tokens.spacing.medium

            StyledText {
                Layout.fillWidth: true
                text: root.heading
                wrapMode: Text.Wrap
            }

            StyledRect {
                Layout.fillWidth: true
                visible: root.textual
                implicitHeight: input.implicitHeight + Tokens.padding.medium * 2
                radius: Tokens.rounding.medium
                color: Colours.palette.m3surface

                TextInput {
                    id: input

                    anchors.fill: parent
                    anchors.margins: Tokens.padding.medium
                    clip: true
                    color: Colours.palette.m3onSurface
                    selectionColor: Colours.palette.m3primary
                    selectedTextColor: Colours.palette.m3onPrimary

                    Keys.onReturnPressed: root.finish(true)
                    Keys.onEnterPressed: root.finish(true)
                    Keys.onEscapePressed: root.finish(false)
                }
            }

            RowLayout {
                Layout.alignment: Qt.AlignRight
                spacing: Tokens.spacing.small

                ToolButton {
                    label: "Cancel"
                    onActivated: root.finish(false)
                }

                ToolButton {
                    label: "OK"
                    onActivated: root.finish(true)
                }
            }
        }
    }
}
