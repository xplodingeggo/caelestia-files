pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import Caelestia.I18n
import qs.components
import qs.services

LazyLoader {
    id: loader

    property string startPath: Quickshell.env("HOME")
    property string filterLabel: Tr.tr("All files")
    property list<string> filters: ["*"]
    property string title: Tr.tr("Select a file")
    // Standalone file manager: no Select/Cancel bar, double-click opens files.
    property bool explorer
    // Picker may return more than one file.
    property bool multiple

    signal accepted(paths: var)
    signal rejected
    signal navigate(path: string)

    function open(): void {
        activeAsync = true;
    }

    function close(): void {
        rejected();
    }

    onAccepted: activeAsync = false
    onRejected: activeAsync = false

    FloatingWindow {
        id: root

        readonly property string home: Quickshell.env("HOME")
        readonly property bool explorer: loader.explorer
        readonly property bool multiple: loader.multiple
        readonly property string filterLabel: loader.filterLabel
        readonly property list<string> filters: loader.filters

        // An absolute directory, or "trash:".
        property string path: loader.startPath
        readonly property bool inTrash: path === "trash:"
        property var back: []
        property var forward: []
        property var recent: []
        property string query

        readonly property alias menu: contextMenu
        readonly property alias prompt: namePrompt
        readonly property alias properties: propertiesDialog
        readonly property alias view: folderContents

        readonly property bool selectionValid: {
            const chosen = folderContents.selectedEntries;
            if (chosen.length === 0 || (chosen.length > 1 && !multiple))
                return false;
            return chosen.every(file => !file.isDir && (filters.includes("*") || filters.some(f => file.name.toLowerCase().endsWith("." + f.toLowerCase()))));
        }

        function accept(): void {
            if (selectionValid)
                loader.accepted(folderContents.selectedEntries.map(e => e.path));
        }

        function rejected(): void {
            loader.rejected();
        }

        function show(target: string): void {
            query = "";
            path = target;
            recent = [target, ...recent.filter(p => p !== target)].slice(0, 15);
            folderContents.focusView();
        }

        function go(target: string): void {
            if (target === path) {
                query = "";
                return;
            }
            back = [...back, path].slice(-100);
            forward = [];
            show(target);
        }

        function goBack(): void {
            if (back.length === 0)
                return;
            forward = [...forward, path];
            const target = back[back.length - 1];
            back = back.slice(0, -1);
            show(target);
        }

        function goForward(): void {
            if (forward.length === 0)
                return;
            back = [...back, path];
            const target = forward[forward.length - 1];
            forward = forward.slice(0, -1);
            show(target);
        }

        function goUp(): void {
            if (!inTrash && path !== "/")
                go(path.slice(0, path.lastIndexOf("/")) || "/");
        }

        Connections {
            function onNavigate(path: string): void {
                root.go(path);
            }

            target: loader
        }

        implicitWidth: 1000
        implicitHeight: 600
        minimumSize.width: 400
        minimumSize.height: 300
        color: Colours.tPalette.m3surface
        surfaceFormat.opaque: false
        title: loader.title

        onVisibleChanged: {
            if (!visible)
                rejected();
        }

        RowLayout {
            anchors.fill: parent

            spacing: 0

            Sidebar {
                Layout.fillHeight: true
                dialog: root
            }

            ColumnLayout {
                Layout.fillWidth: true
                Layout.fillHeight: true

                spacing: 0

                HeaderBar {
                    id: header

                    Layout.fillWidth: true
                    dialog: root
                }

                FolderContents {
                    id: folderContents

                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    dialog: root
                    header: header
                }

                DialogButtons {
                    visible: !root.explorer
                    Layout.fillWidth: true
                    dialog: root
                }
            }
        }

        // Mouse thumb buttons. Other buttons pass through.
        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.BackButton | Qt.ForwardButton
            onClicked: e => e.button === Qt.BackButton ? root.goBack() : root.goForward()
        }

        ContextMenu {
            id: contextMenu
        }

        NamePrompt {
            id: namePrompt

            onClosed: folderContents.focusView()
        }

        PropertiesDialog {
            id: propertiesDialog

            onClosed: folderContents.focusView()
        }

        Behavior on color {
            CAnim {}
        }
    }
}
