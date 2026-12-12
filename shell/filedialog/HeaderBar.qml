pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import qs.components
import qs.services

StyledRect {
    id: root

    required property var dialog
    property bool editingPath

    readonly property var crumbs: {
        const path = dialog.path;
        if (path === "trash:")
            return [{name: "Trash", path: path}];
        const home = dialog.home;
        const inHome = path === home || path.startsWith(home + "/");
        const result = [{name: inHome ? "Home" : "/", path: inHome ? home : "/"}];
        let walked = inHome ? home : "";
        for (const part of path.slice(walked.length).split("/").filter(p => p)) {
            walked += "/" + part;
            result.push({name: part, path: walked});
        }
        return result;
    }

    function editPath(): void {
        editingPath = true;
        pathInput.text = dialog.inTrash ? "/" : dialog.path;
        pathInput.forceActiveFocus();
        pathInput.selectAll();
    }

    function focusSearch(): void {
        searchInput.forceActiveFocus();
        searchInput.selectAll();
    }

    function submitPath(): void {
        let target = pathInput.text.trim();
        if (target === "~" || target.startsWith("~/"))
            target = dialog.home + target.slice(1);
        else if (target !== "" && !target.startsWith("/"))
            target = `${dialog.path}/${target}`;
        target = target.replace(/\/+/g, "/").replace(/(.)\/$/, "$1");
        editingPath = false;
        if (target !== "")
            dialog.go(target);
    }

    function shortPath(path: string): string {
        if (path === "trash:")
            return "Trash";
        return path.startsWith(dialog.home) ? "~" + path.slice(dialog.home.length) : path;
    }

    function popup(button: Item, items: var): void {
        const pos = button.mapToItem(dialog.menu, 0, button.height);
        dialog.menu.popup(pos.x, pos.y, items);
    }

    implicitHeight: inner.implicitHeight + Tokens.padding.medium * 2
    color: Colours.tPalette.m3surfaceContainer

    RowLayout {
        id: inner

        anchors.fill: parent
        anchors.margins: Tokens.padding.medium
        spacing: Tokens.spacing.extraSmall

        ToolButton {
            icon: "arrow_back"
            disabled: root.dialog.back.length === 0
            onActivated: root.dialog.goBack()
        }

        ToolButton {
            icon: "arrow_forward"
            disabled: root.dialog.forward.length === 0
            onActivated: root.dialog.goForward()
        }

        ToolButton {
            icon: "arrow_upward"
            disabled: root.dialog.inTrash || root.dialog.path === "/"
            onActivated: root.dialog.goUp()
        }

        ToolButton {
            id: historyButton

            icon: "history"
            disabled: root.dialog.recent.length === 0
            onActivated: root.popup(historyButton, root.dialog.recent.map(p => ({
                        icon: p === "trash:" ? "delete" : "folder",
                        label: root.shortPath(p),
                        action: () => root.dialog.go(p)
                    })))
        }

        StyledRect {
            Layout.fillWidth: true
            Layout.fillHeight: true

            radius: Tokens.rounding.medium
            color: Colours.tPalette.m3surfaceContainerHigh
            clip: true

            // Click the empty part of the bar to type a path.
            MouseArea {
                anchors.fill: parent
                cursorShape: Qt.IBeamCursor
                onClicked: root.editPath()
            }

            Row {
                // Keeps the last folder visible when the path is too long.
                x: Math.min(0, parent.width - width)
                anchors.verticalCenter: parent.verticalCenter
                visible: !root.editingPath

                Repeater {
                    model: root.crumbs

                    Row {
                        id: crumb

                        required property var modelData
                        required property int index

                        StyledText {
                            anchors.verticalCenter: parent.verticalCenter
                            visible: crumb.index > 1 || (crumb.index === 1 && root.crumbs[0].name !== "/")
                            text: "/"
                            color: Colours.palette.m3outline
                        }

                        ToolButton {
                            label: crumb.modelData.name
                            onActivated: root.dialog.go(crumb.modelData.path)
                        }
                    }
                }
            }

            TextInput {
                id: pathInput

                anchors.fill: parent
                anchors.leftMargin: Tokens.padding.medium
                anchors.rightMargin: Tokens.padding.medium
                visible: root.editingPath
                verticalAlignment: TextInput.AlignVCenter
                clip: true
                color: Colours.palette.m3onSurface
                selectionColor: Colours.palette.m3primary
                selectedTextColor: Colours.palette.m3onPrimary

                Keys.onReturnPressed: root.submitPath()
                Keys.onEnterPressed: root.submitPath()
                Keys.onEscapePressed: {
                    root.editingPath = false;
                    root.dialog.view.focusView();
                }
                onActiveFocusChanged: {
                    if (!activeFocus)
                        root.editingPath = false;
                }
            }
        }

        StyledRect {
            Layout.fillHeight: true
            implicitWidth: searchInput.activeFocus || root.dialog.query !== "" ? 220 : 130
            visible: !root.dialog.inTrash

            radius: Tokens.rounding.medium
            color: Colours.tPalette.m3surfaceContainerHigh

            MaterialIcon {
                id: searchIcon

                anchors.left: parent.left
                anchors.leftMargin: Tokens.padding.small
                anchors.verticalCenter: parent.verticalCenter
                text: "search"
                color: Colours.palette.m3outline
            }

            TextInput {
                id: searchInput

                anchors.left: searchIcon.right
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.bottom: parent.bottom
                anchors.leftMargin: Tokens.padding.small
                anchors.rightMargin: Tokens.padding.small
                verticalAlignment: TextInput.AlignVCenter
                clip: true
                color: Colours.palette.m3onSurface
                selectionColor: Colours.palette.m3primary
                selectedTextColor: Colours.palette.m3onPrimary

                onTextEdited: root.dialog.query = text
                Keys.onEscapePressed: {
                    root.dialog.query = "";
                    root.dialog.view.focusView();
                }
                Keys.onReturnPressed: root.dialog.view.focusView()
                Keys.onDownPressed: root.dialog.view.focusView()

                Connections {
                    function onQueryChanged(): void {
                        if (searchInput.text !== root.dialog.query)
                            searchInput.text = root.dialog.query;
                    }

                    target: root.dialog
                }

                StyledText {
                    anchors.verticalCenter: parent.verticalCenter
                    visible: searchInput.text === ""
                    text: "Search"
                    color: Colours.palette.m3outline
                }
            }
        }

        ToolButton {
            icon: Settings.viewMode === "grid" ? "view_list" : "grid_view"
            onActivated: Settings.viewMode = Settings.viewMode === "grid" ? "list" : "grid"
        }

        ToolButton {
            id: sortButton

            icon: "sort"
            onActivated: {
                const items = [["name", "Name"], ["mtime", "Date modified"], ["size", "Size"], ["type", "Type"]].map(([key, label]) => ({
                            icon: Settings.sortKey === key ? "check" : "sort",
                            label: label,
                            action: () => Settings.sortKey = key
                        }));
                items.push({
                    icon: Settings.sortReverse ? "check" : "swap_vert",
                    label: "Reverse order",
                    action: () => Settings.sortReverse = !Settings.sortReverse
                });
                root.popup(sortButton, items);
            }
        }
    }
}
