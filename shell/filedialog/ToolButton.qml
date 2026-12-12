import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import qs.components
import qs.services

// Flat button with an icon, a label, or both.
StyledRect {
    id: root

    property string icon
    property string label
    property bool disabled
    property bool checked

    signal activated

    implicitWidth: Math.max(implicitHeight, row.implicitWidth + Tokens.padding.medium * 2)
    implicitHeight: row.implicitHeight + Tokens.padding.small * 2
    radius: Tokens.rounding.medium
    color: Qt.alpha(Colours.palette.m3secondaryContainer, checked ? 1 : 0)

    StateLayer {
        disabled: root.disabled
        onClicked: root.activated()
    }

    RowLayout {
        id: row

        anchors.centerIn: parent
        spacing: Tokens.spacing.small

        MaterialIcon {
            visible: root.icon !== ""
            text: root.icon
            color: root.disabled ? Colours.palette.m3outline : Colours.palette.m3onSurface
        }

        StyledText {
            visible: root.label !== ""
            text: root.label
            color: root.disabled ? Colours.palette.m3outline : Colours.palette.m3onSurface
        }
    }
}
