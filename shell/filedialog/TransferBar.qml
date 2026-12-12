pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import qs.components
import qs.services

// Errors and running jobs, shown over the bottom of the file view.
ColumnLayout {
    id: root

    spacing: Tokens.spacing.small

    StyledRect {
        Layout.fillWidth: true
        visible: FileOps.error !== ""
        implicitHeight: errorText.implicitHeight + Tokens.padding.medium * 2
        radius: Tokens.rounding.medium
        color: Colours.palette.m3errorContainer

        StyledText {
            id: errorText

            anchors.fill: parent
            anchors.margins: Tokens.padding.medium
            text: FileOps.error
            wrapMode: Text.Wrap
            maximumLineCount: 4
            elide: Text.ElideRight
            color: Colours.palette.m3onErrorContainer
        }

        MouseArea {
            anchors.fill: parent
            onClicked: FileOps.error = ""
        }
    }

    Repeater {
        model: FileOps.jobs

        StyledRect {
            id: job

            required property var modelData
            readonly property real fraction: modelData.total > 0 ? modelData.done / modelData.total : 0

            Layout.fillWidth: true
            implicitHeight: inner.implicitHeight + Tokens.padding.medium * 2
            radius: Tokens.rounding.medium
            color: Colours.palette.m3surfaceContainerHighest

            RowLayout {
                id: inner

                anchors.fill: parent
                anchors.margins: Tokens.padding.medium
                spacing: Tokens.spacing.medium

                StyledText {
                    text: job.modelData.total > 0 ? `${job.modelData.label} ${Math.floor(job.fraction * 100)}%` : `${job.modelData.label}...`
                }

                StyledRect {
                    Layout.fillWidth: true
                    implicitHeight: 6
                    radius: Tokens.rounding.full
                    color: Colours.palette.m3surface

                    StyledRect {
                        width: parent.width * job.fraction
                        height: parent.height
                        radius: Tokens.rounding.full
                        color: Colours.palette.m3primary
                    }
                }

                ToolButton {
                    icon: "close"
                    onActivated: job.modelData.signal(15)
                }
            }
        }
    }
}
