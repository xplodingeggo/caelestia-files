pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Caelestia.Config
import Caelestia.Models
import qs.components
import qs.components.controls
import qs.components.effects
import qs.components.images
import qs.services

Item {
    id: root

    required property var dialog
    required property var header

    property var raw: []
    property var items: []
    property list<string> selected: []
    readonly property var selectedEntries: items.filter(e => selected.includes(e.path))
    // Set while the arrow keys drive the view, so the current item looks hovered.
    property bool keyboardNav
    property bool searching
    property bool truncated
    property string listError
    // Letters typed at the view, used to jump to a name and to cycle its matches.
    property string typeBuffer: ""
    property double typeTime: 0

    readonly property bool grid: Settings.viewMode === "grid"
    readonly property bool inSearch: dialog.query !== "" && !dialog.inTrash
    readonly property string currentPath: items[view.currentIndex]?.path ?? ""
    // Grid cells stretch with the window so long names get the room they need.
    readonly property int gridColumns: Math.max(1, Math.floor(view.width / (Sizes.gridCellMin + Tokens.spacing.small)))
    readonly property real gridCellWidth: view.width / gridColumns

    function focusView(): void {
        view.forceActiveFocus();
    }

    // full: the folder or query changed, so forget selection and scroll.
    function reload(full: bool): void {
        if (full) {
            raw = [];
            selected = [];
            view.currentIndex = -1;
            apply();
        }
        truncated = false;
        listError = "";
        searching = inSearch;
        if (dialog.inTrash) {
            query.run(["trash"]);
        } else {
            const args = inSearch ? ["search", dialog.path, dialog.query] : ["list", dialog.path];
            if (Settings.showHidden)
                args.push("--hidden");
            query.run(args);
        }
    }

    function compare(a: var, b: var): int {
        if (a.isDir !== b.isDir)
            return a.isDir ? -1 : 1;
        const byName = a.name.localeCompare(b.name, undefined, {numeric: true});
        let result = 0;
        if (Settings.sortKey === "size")
            result = a.size - b.size;
        else if (Settings.sortKey === "mtime")
            result = b.mtime - a.mtime; // newest first
        else if (Settings.sortKey === "type")
            result = a.mime.localeCompare(b.mime);
        result = result || byName;
        return Settings.sortReverse ? -result : result;
    }

    // Re-sorts and swaps the model without losing the place in it.
    function apply(): void {
        const current = currentPath;
        const scroll = view.contentY;
        const sorted = [...raw].sort(compare);
        items = sorted;
        view.currentIndex = sorted.findIndex(e => e.path === current);
        selected = selected.filter(p => sorted.some(e => e.path === p));
        view.contentY = scroll;
        view.returnToBounds();
    }

    // ctrl toggles one entry, shift selects the range from the current one.
    function select(index: int, mods: int): void {
        const path = items[index].path;
        const many = dialog.explorer || dialog.multiple;
        if (many && (mods & Qt.ControlModifier)) {
            selected = selected.includes(path) ? selected.filter(p => p !== path) : [...selected, path];
        } else if (many && (mods & Qt.ShiftModifier) && view.currentIndex >= 0) {
            const from = Math.min(view.currentIndex, index);
            const to = Math.max(view.currentIndex, index);
            selected = items.slice(from, to + 1).map(e => e.path);
            return;
        } else {
            selected = [path];
        }
        view.currentIndex = index;
    }

    // Arrow keys: the selection follows, and shift extends from the anchor.
    function moveTo(index: int, mods: int): void {
        if (items.length === 0)
            return;
        const target = Math.max(0, Math.min(items.length - 1, index));
        keyboardNav = true;
        if ((mods & Qt.ShiftModifier) && (dialog.explorer || dialog.multiple) && view.currentIndex >= 0) {
            const range = [...selected];
            const step = target > view.currentIndex ? 1 : -1;
            for (let i = view.currentIndex; i !== target + step; i += step)
                if (!range.includes(items[i].path))
                    range.push(items[i].path);
            selected = range;
        } else {
            selected = [items[target].path];
        }
        view.currentIndex = target;
        view.positionViewAtIndex(target, GridView.Contain);
    }

    function activate(entry: var): void {
        if (dialog.inTrash)
            return;
        if (entry.isDir)
            dialog.go(entry.path);
        else if (dialog.explorer)
            // Executable binaries run from their own folder; everything else opens in its app.
            Quickshell.execDetached(["sh", "-c", 'if [ -x "$1" ] && head -c4 "$1" | grep -q ELF; then cd "${1%/*}/" && exec "$1"; else exec xdg-open "$1"; fi', "sh", entry.path]);
        else
            dialog.accept();
    }

    function handleDrop(drop: var, target: string, area: Item): void {
        if (!drop.hasUrls || dialog.inTrash)
            return;
        // Always report a copy so the other app never deletes its file.
        drop.accept(Qt.CopyAction);
        const paths = drop.urls.map(u => u.toString()).filter(u => u.startsWith("file://")).map(u => decodeURIComponent(u.slice(7))).filter(p => {
            const parent = p.slice(0, p.lastIndexOf("/")) || "/";
            return p !== target && parent !== target && !target.startsWith(p + "/");
        });
        if (paths.length === 0)
            return;
        const pos = area.mapToItem(dialog.menu, drop.x, drop.y);
        const name = target.slice(target.lastIndexOf("/") + 1) || "/";
        dialog.menu.popup(pos.x, pos.y, [
            {icon: "drive_file_move", label: `Move to ${name}`, action: () => FileOps.run(["move", target, ...paths], "Moving")},
            {icon: "content_copy", label: `Copy to ${name}`, action: () => FileOps.run(["copy", target, ...paths], "Copying")},
            {icon: "close", label: "Cancel", action: () => {}}
        ]);
    }

    function rename(): void {
        if (selected.length !== 1 || dialog.inTrash)
            return;
        const path = selected[0];
        dialog.prompt.ask("Rename", path.slice(path.lastIndexOf("/") + 1), name => FileOps.run(["rename", path, name], "Renaming"));
    }

    function newFolder(): void {
        if (dialog.inTrash)
            return;
        const dir = dialog.path;
        dialog.prompt.ask("New folder", "New folder", name => FileOps.run(["mkdir", dir, name], "Creating"));
    }

    function trash(): void {
        if (dialog.inTrash)
            removeForever();
        else if (selected.length > 0)
            FileOps.run(["trash", ...selected], "Trashing");
    }

    function removeForever(): void {
        const paths = [...selected];
        if (paths.length === 0)
            return;
        const what = paths.length === 1 ? `"${selectedEntries[0].name}"` : `${paths.length} items`;
        dialog.prompt.confirm(`Permanently delete ${what}? This cannot be undone.`, () => FileOps.run(["delete", ...paths], "Deleting"));
    }

    function properties(): void {
        if (!dialog.inTrash)
            dialog.properties.show(selected.length > 0 ? [...selected] : [dialog.path]);
    }

    function openWith(x: real, y: real, path: string): void {
        apps.target = path;
        apps.at = Qt.point(x, y);
        apps.run(["apps", path]);
    }

    function showMenu(x: real, y: real): void {
        const list = [];
        const add = (icon, label, keys, action) => list.push({icon: icon, label: label, keys: keys, action: action});
        const paths = [...selected];
        const one = paths.length === 1 ? selectedEntries[0] : null;

        if (dialog.inTrash) {
            if (paths.length > 0) {
                add("restore_from_trash", "Restore", "", () => FileOps.run(["restore", ...paths], "Restoring"));
                add("delete_forever", "Delete permanently", "Del", removeForever);
            }
            if (items.length > 0)
                add("delete_sweep", "Empty trash", "", () => dialog.prompt.confirm("Permanently delete everything in the trash?", () => FileOps.run(["emptytrash"], "Emptying trash")));
        } else {
            if (one) {
                add("open_in_new", "Open", "Enter", () => activate(one));
                if (!one.isDir)
                    add("apps", "Open with...", "", () => openWith(x, y, one.path));
                if (!one.isDir && /\.(zip|7z|rar|iso|tar|tgz|tbz2|txz|tar\.(gz|xz|bz2|zst))$/i.test(one.name))
                    add("unarchive", "Extract here", "", () => FileOps.run(["extract", one.path], "Extracting"));
                if (one.isDir && Settings.isPinned(one.path))
                    add("keep_off", "Unpin from Quick access", "", () => Settings.unpin(one.path));
                else if (one.isDir)
                    add("keep", "Pin to Quick access", "", () => Settings.pin([one.path]));
                if (inSearch)
                    add("folder_open", "Open containing folder", "", () => dialog.go(one.path.slice(0, one.path.lastIndexOf("/")) || "/"));
            }
            if (paths.length > 0) {
                add("content_cut", "Cut", "Ctrl+X", () => FileOps.cut(paths));
                add("content_copy", "Copy", "Ctrl+C", () => FileOps.copy(paths));
            }
            if (FileOps.clipboard.length > 0) {
                const into = one?.isDir ? one.path : dialog.path;
                add("content_paste", one?.isDir ? "Paste into folder" : "Paste", "Ctrl+V", () => FileOps.paste(into));
            }
            if (paths.length > 0) {
                add("archive", "Compress to tar.gz", "", () => compressMenu(x, y, "tar.gz"));
                add("folder_zip", "Compress to zip", "", () => compressMenu(x, y, "zip"));
            }
            if (one) {
                add("edit", "Rename", "F2", rename);
                add("link", "Copy path", "", () => Quickshell.clipboardText = one.path);
                if (one.isDir)
                    add("terminal", "Open terminal here", "", () => openTerminal(one.path));
            }
            if (paths.length > 0) {
                add("delete", "Move to trash", "Del", trash);
                add("delete_forever", "Delete permanently", "Shift+Del", removeForever);
            }
            if (FileOps.history.length > 0)
                add("undo", "Undo", "Ctrl+Z", () => FileOps.undo());
            if (paths.length === 0) {
                const here = dialog.path;
                if (Settings.isPinned(here))
                    add("keep_off", "Unpin this folder", "", () => Settings.unpin(here));
                else
                    add("keep", "Pin this folder", "", () => Settings.pin([here]));
                add("create_new_folder", "New folder", "Ctrl+Shift+N", newFolder);
                add("terminal", "Open terminal here", "Alt+Shift+F4", () => openTerminal(here));
                add("visibility", Settings.showHidden ? "Hide hidden files" : "Show hidden files", "Ctrl+H", () => Settings.showHidden = !Settings.showHidden);
            }
            add("info", "Properties", "Alt+Enter", properties);
        }
        if (list.length > 0)
            dialog.menu.popup(x, y, list);
    }

    // Opens the configured terminal in dir.
    function openTerminal(dir: string): void {
        Quickshell.execDetached({
            command: [...GlobalConfig.general.apps.terminal],
            workingDirectory: dir
        });
    }

    // Right-click -> Compress, then pick a level. The archive lands beside the
    // item, or in the current folder when several items are selected.
    function compressMenu(x: real, y: real, format: string): void {
        dialog.menu.popup(x, y, [
            {icon: "bolt", label: "Fast (level 1)", action: () => compress(format, 1)},
            {icon: "balance", label: "Normal (level 6)", action: () => compress(format, 6)},
            {icon: "verified", label: "Best (level 9)", action: () => compress(format, 9)}
        ]);
    }

    function compress(format: string, level: int): void {
        if (dialog.inTrash || selected.length === 0)
            return;
        const paths = [...selected];
        const dir = paths.length === 1 ? paths[0].slice(0, paths[0].lastIndexOf("/")) || "/" : dialog.path;
        FileOps.run(["compress", format, String(level), dir, ...paths], `Compressing to ${format}`);
    }

    // Typing letters selects the first name that starts with them. Pressing one
    // letter again cycles through the entries that start with it.
    function typeAhead(text: string): void {
        if (items.length === 0)
            return;
        const now = Date.now();
        typeBuffer = now - typeTime > 800 ? text : typeBuffer + text;
        typeTime = now;

        const lower = typeBuffer.toLowerCase();
        const repeat = /^(.)\1+$/.test(lower);
        const needle = repeat ? lower[0] : lower;
        const start = repeat ? (view.currentIndex + 1) % items.length : 0;
        for (let step = 0; step < items.length; step++) {
            const index = (start + step) % items.length;
            if (items[index].name.toLowerCase().startsWith(needle)) {
                moveTo(index, 0);
                return;
            }
        }
    }

    function handleKey(event: var): void {
        const ctrl = event.modifiers & Qt.ControlModifier;
        const alt = event.modifiers & Qt.AltModifier;
        const shift = event.modifiers & Qt.ShiftModifier;
        const columns = grid ? Math.max(1, Math.floor(view.width / view.cellWidth)) : 1;
        const page = columns * Math.max(1, Math.floor(view.height / view.cellHeight));
        const at = view.currentIndex;
        const key = event.key;

        if (alt && shift && key === Qt.Key_F4)
            openTerminal(dialog.path);
        else if (alt && key === Qt.Key_Left)
            dialog.goBack();
        else if (alt && key === Qt.Key_Right)
            dialog.goForward();
        else if (alt && key === Qt.Key_Up)
            dialog.goUp();
        else if (alt && (key === Qt.Key_Return || key === Qt.Key_Enter))
            properties();
        else if (key === Qt.Key_Left)
            moveTo(at < 0 ? 0 : at - 1, event.modifiers);
        else if (key === Qt.Key_Right)
            moveTo(at < 0 ? 0 : at + 1, event.modifiers);
        else if (key === Qt.Key_Up)
            moveTo(at < 0 ? 0 : (at - columns < 0 ? at : at - columns), event.modifiers);
        else if (key === Qt.Key_Down)
            moveTo(at < 0 ? 0 : at + columns, event.modifiers);
        else if (key === Qt.Key_Home)
            moveTo(0, event.modifiers);
        else if (key === Qt.Key_End)
            moveTo(items.length - 1, event.modifiers);
        else if (key === Qt.Key_PageUp)
            moveTo(at - page, event.modifiers);
        else if (key === Qt.Key_PageDown)
            moveTo(at + page, event.modifiers);
        else if (key === Qt.Key_Return || key === Qt.Key_Enter) {
            if (at >= 0)
                activate(items[at]);
        } else if (key === Qt.Key_Escape) {
            if (dialog.query !== "")
                dialog.query = "";
            view.currentIndex = -1;
            selected = [];
        } else if (ctrl && key === Qt.Key_C)
            FileOps.copy([...selected]);
        else if (ctrl && key === Qt.Key_X)
            FileOps.cut([...selected]);
        else if (ctrl && key === Qt.Key_V) {
            if (!dialog.inTrash)
                FileOps.paste(dialog.path);
        } else if (ctrl && key === Qt.Key_Z)
            FileOps.undo();
        else if (ctrl && key === Qt.Key_A) {
            if (dialog.explorer || dialog.multiple)
                selected = items.map(e => e.path);
        } else if (ctrl && key === Qt.Key_H)
            Settings.showHidden = !Settings.showHidden;
        else if (ctrl && key === Qt.Key_F)
            header.focusSearch();
        else if (ctrl && key === Qt.Key_L)
            header.editPath();
        else if (ctrl && shift && key === Qt.Key_N)
            newFolder();
        else if (key === Qt.Key_F2)
            rename();
        else if (key === Qt.Key_F5)
            reload(false);
        else if (key === Qt.Key_Delete)
            shift ? removeForever() : trash();
        else if (key === Qt.Key_Backspace)
            dialog.goUp();
        else if (!ctrl && !alt && event.text.length === 1 && event.text.charCodeAt(0) >= 0x20)
            typeAhead(event.text);
        else
            return;
        event.accepted = true;
    }

    Component.onCompleted: reload(true)

    Connections {
        function onPathChanged(): void {
            reloadFull.restart();
        }

        function onQueryChanged(): void {
            reloadFull.restart();
        }

        target: root.dialog
    }

    Connections {
        function onSortKeyChanged(): void {
            root.apply();
        }

        function onSortReverseChanged(): void {
            root.apply();
        }

        function onShowHiddenChanged(): void {
            root.reload(false);
        }

        target: Settings
    }

    Connections {
        function onFinished(): void {
            refresh.restart();
        }

        target: FileOps
    }

    // Path and query often change together, and typing should not restart a search per key.
    Timer {
        id: reloadFull

        interval: root.dialog.query === "" ? 1 : 250
        onTriggered: root.reload(true)
    }

    Timer {
        id: refresh

        interval: 200
        onTriggered: {
            if (!root.inSearch)
                root.reload(false);
        }
    }

    // The watcher below stays silent when the folder itself is removed.
    Timer {
        interval: 3000
        running: !root.dialog.inTrash
        repeat: true
        onTriggered: exists.running = true
    }

    Process {
        id: exists

        command: ["test", "-d", root.dialog.path]
        onExited: code => {
            if (code !== 0 && root.listError === "")
                root.reload(false);
        }
    }

    // Only used to notice changes made by other programs.
    FileSystemModel {
        path: root.dialog.inTrash ? `${root.dialog.home}/.local/share/Trash/files` : root.dialog.path
        showHidden: true
        onEntriesChanged: refresh.restart()
    }

    Query {
        id: query

        onMessage: data => {
            if (data.done) {
                root.searching = false;
                root.truncated = data.truncated;
                return;
            }
            root.raw = root.inSearch ? [...root.raw, ...data.entries] : data.entries;
            root.apply();
        }
        onFailed: error => {
            root.searching = false;
            // The folder was deleted or unmounted under us: step up to what is left.
            const path = root.dialog.path;
            if (error.includes("No such file") && path !== "/" && !root.dialog.inTrash) {
                root.dialog.show(path.slice(0, path.lastIndexOf("/")) || "/");
                return;
            }
            root.raw = [];
            root.apply();
            root.listError = error;
        }
    }

    Query {
        id: apps

        property string target
        property point at

        onMessage: data => {
            const file = target;
            const list = data.apps.map(app => ({
                        icon: "apps",
                        label: app.name,
                        action: () => Quickshell.execDetached(["python3", Quickshell.shellDir + "/scripts/fsinfo.py", "launch", app.id, file])
                    }));
            if (list.length === 0)
                FileOps.error = "No app is registered for this file type";
            else
                root.dialog.menu.popup(at.x, at.y, list);
        }
    }

    StyledRect {
        anchors.fill: parent
        color: Colours.tPalette.m3surfaceContainer

        layer.enabled: true
        layer.effect: Mask {
            maskSource: mask
            maskInverted: true
        }
    }

    Item {
        id: mask

        anchors.fill: parent
        layer.enabled: true
        visible: false

        Rectangle {
            anchors.fill: parent
            anchors.margins: Tokens.padding.extraSmall
            radius: Tokens.rounding.medium
        }
    }

    ColumnLayout {
        anchors.centerIn: parent
        visible: root.items.length === 0 && !root.searching

        MaterialIcon {
            Layout.alignment: Qt.AlignHCenter
            text: "scan_delete"
            color: Colours.palette.m3outline
            fontStyle: Tokens.font.icon.builders.extraLarge.scale(2).weight(Font.Medium).build()
        }

        StyledText {
            Layout.alignment: Qt.AlignHCenter
            Layout.maximumWidth: root.width - Tokens.padding.medium * 4
            wrapMode: Text.Wrap
            text: root.listError !== "" ? root.listError : root.inSearch ? "Nothing found" : "This folder is empty"
            color: Colours.palette.m3outline
            font: Tokens.font.body.builders.large.weight(Font.Medium).build()
        }
    }

    // Under the grid: right-click and drops on empty space.
    MouseArea {
        id: background

        anchors.fill: parent
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        onClicked: e => {
            root.selected = [];
            view.currentIndex = -1;
            root.focusView();
            if (e.button === Qt.RightButton) {
                const pos = mapToItem(root.dialog.menu, e.x, e.y);
                root.showMenu(pos.x, pos.y);
            }
        }

        DropArea {
            id: backgroundDrop

            anchors.fill: parent
            onDropped: drop => root.handleDrop(drop, root.dialog.path, backgroundDrop)
        }
    }

    // List view column titles. Click to sort.
    RowLayout {
        id: columns

        anchors.left: view.left
        anchors.right: view.right
        anchors.top: parent.top
        anchors.topMargin: Tokens.padding.medium
        anchors.rightMargin: Tokens.padding.medium
        visible: !root.grid
        height: visible ? implicitHeight : 0
        spacing: Tokens.spacing.medium

        component Column: ToolButton {
            property string key
            property string title

            label: title
            icon: Settings.sortKey === key ? (Settings.sortReverse ? "arrow_upward" : "arrow_downward") : ""
            onActivated: {
                if (Settings.sortKey === key)
                    Settings.sortReverse = !Settings.sortReverse;
                else
                    Settings.sortKey = key;
            }
        }

        Column {
            key: "name"
            title: "Name"
        }

        Item {
            Layout.fillWidth: true
        }

        Column {
            key: "size"
            title: "Size"
            Layout.preferredWidth: Sizes.sizeColumn
        }

        Column {
            key: "mtime"
            title: root.dialog.inTrash ? "Deleted" : "Modified"
            Layout.preferredWidth: Sizes.dateColumn
        }
    }

    GridView {
        id: view

        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: columns.visible ? columns.bottom : parent.top
        anchors.bottom: parent.bottom
        anchors.margins: Tokens.padding.extraSmall + Tokens.padding.medium

        cellWidth: root.grid ? root.gridCellWidth : width
        cellHeight: root.grid ? Sizes.itemWidth + Tokens.spacing.large + Tokens.padding.medium * 2 + Sizes.rowHeight / 2 : Sizes.rowHeight

        clip: true
        focus: true
        currentIndex: -1
        keyNavigationEnabled: false
        boundsBehavior: Flickable.StopAtBounds
        // The mouse drags files, not the view. The wheel still scrolls.
        acceptedButtons: Qt.NoButton

        model: root.items
        delegate: FileEntry {}
        Keys.onPressed: event => root.handleKey(event)

        StyledScrollBar.vertical: StyledScrollBar {
            flickable: view
        }
    }

    StyledRect {
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        anchors.margins: Tokens.padding.medium

        visible: status.text !== ""
        implicitWidth: Math.min(status.implicitWidth + Tokens.padding.medium * 2, root.width - Tokens.padding.medium * 2)
        implicitHeight: status.implicitHeight + Tokens.padding.small * 2
        radius: Tokens.rounding.medium
        color: Colours.palette.m3surfaceContainerHigh

        StyledText {
            id: status

            anchors.fill: parent
            anchors.margins: Tokens.padding.small
            anchors.leftMargin: Tokens.padding.medium
            elide: Text.ElideMiddle
            text: {
                if (root.searching)
                    return `Searching... ${root.items.length} found`;
                if (root.selectedEntries.length > 1)
                    return `${root.selectedEntries.length} selected`;
                if (root.selectedEntries.length === 1) {
                    const one = root.selectedEntries[0];
                    return root.inSearch || root.dialog.inTrash ? `${one.orig ?? one.path}` : `"${one.name}" selected`;
                }
                return root.truncated ? "Showing the first 500 matches" : "";
            }
        }
    }

    TransferBar {
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        anchors.margins: Tokens.padding.medium
    }

    function sizeText(bytes: real): string {
        const units = ["B", "KiB", "MiB", "GiB", "TiB"];
        let unit = 0;
        while (bytes >= 1024 && unit < units.length - 1) {
            bytes /= 1024;
            unit++;
        }
        return `${unit === 0 ? bytes : bytes.toFixed(1)} ${units[unit]}`;
    }

    component FileEntry: StyledRect {
        id: item

        required property int index
        required property var modelData
        readonly property bool isSelected: root.selected.includes(modelData.path)
        readonly property bool isVideo: modelData.mime.startsWith("video/") && !root.dialog.inTrash
        readonly property string videoThumb: isVideo ? Thumbs.ready[Thumbs.key(modelData)] ?? "" : ""

        Component.onCompleted: {
            if (isVideo)
                Thumbs.request(modelData);
        }

        width: root.grid ? Math.max(1, root.gridCellWidth - Tokens.spacing.small) : view.width - Tokens.padding.medium
        height: root.grid ? view.cellHeight - Tokens.spacing.small : Sizes.rowHeight - 2

        radius: root.grid ? Tokens.rounding.large : Tokens.rounding.small
        color: Qt.alpha(Colours.tPalette.m3surfaceContainerHighest, isSelected ? Colours.tPalette.m3surfaceContainerHighest.a : 0)
        opacity: FileOps.cutting && FileOps.clipboard.includes(modelData.path) ? 0.5 : 1
        clip: true

        StateLayer {
            id: layer

            acceptedButtons: Qt.LeftButton | Qt.RightButton
            preventStealing: true
            manualHoverOverride: root.keyboardNav && item.GridView.isCurrentItem
            drag.target: root.dialog.inTrash ? undefined : dragger
            onPositionChanged: root.keyboardNav = false
            onPressed: e => {
                root.focusView();
                root.keyboardNav = false;
                if (e.button !== Qt.LeftButton)
                    return;
                if (e.modifiers & (Qt.ControlModifier | Qt.ShiftModifier))
                    root.select(item.index, e.modifiers);
                else if (!item.isSelected)
                    root.select(item.index, 0);
                item.grabToImage(result => dragger.Drag.imageSource = result.url);
            }
            onClicked: e => {
                if (e.button === Qt.RightButton) {
                    if (!item.isSelected)
                        root.select(item.index, 0);
                    const pos = mapToItem(root.dialog.menu, e.x, e.y);
                    root.showMenu(pos.x, pos.y);
                } else if (!(e.modifiers & (Qt.ControlModifier | Qt.ShiftModifier))) {
                    root.select(item.index, 0);
                }
            }
            onDoubleClicked: e => {
                if (e.button === Qt.LeftButton)
                    root.activate(item.modelData);
            }
        }

        Item {
            id: dragger

            Drag.active: layer.drag.active
            Drag.dragType: Drag.Automatic
            Drag.supportedActions: Qt.CopyAction
            Drag.proposedAction: Qt.CopyAction
            Drag.mimeData: ({
                    "text/uri-list": layer.pressed ? root.selected.map(p => FileOps.uri(p)).join("\r\n") : ""
                })
        }

        DropArea {
            id: folderDrop

            anchors.fill: parent
            enabled: item.modelData.isDir
            onDropped: drop => root.handleDrop(drop, item.modelData.path, folderDrop)
        }

        StyledRect {
            anchors.fill: parent
            radius: item.radius
            visible: folderDrop.containsDrag
            color: Qt.alpha(Colours.palette.m3primary, 0.25)
        }

        CachingIconImage {
            id: icon

            x: root.grid ? (item.width - width) / 2 : Tokens.padding.small
            y: root.grid ? Tokens.padding.medium : (item.height - height) / 2
            implicitSize: root.grid ? Sizes.itemWidth - Tokens.padding.medium * 2 : Sizes.rowHeight - 12

            source: {
                const file = item.modelData;
                if (file.mime.startsWith("image/") && !root.dialog.inTrash)
                    return Qt.resolvedUrl(file.path);
                if (item.isVideo && item.videoThumb !== "")
                    return Qt.resolvedUrl(item.videoThumb);
                if (!file.isDir)
                    return Quickshell.iconPath(file.mime.replace("/", "-"), "application-x-zerosize");
                if (root.dialog.path === root.dialog.home && ["Desktop", "Documents", "Downloads", "Music", "Pictures", "Public", "Templates", "Videos"].includes(file.name))
                    return Quickshell.iconPath(`folder-${file.name.toLowerCase()}`);
                return Quickshell.iconPath("inode-directory");
            }
        }

        // Tells a video thumbnail apart from a photo.
        MaterialIcon {
            anchors.centerIn: icon
            visible: item.videoThumb !== "" && root.grid
            text: "play_circle"
            fill: 1
            color: "white"
            opacity: 0.85
            fontStyle: Tokens.font.icon.builders.extraLarge.build()
        }

        StyledText {
            x: root.grid ? Tokens.padding.small : icon.x + icon.width + Tokens.spacing.medium
            y: root.grid ? icon.y + icon.height + Tokens.spacing.small : (item.height - height) / 2
            width: root.grid ? item.width - Tokens.padding.small * 2 : item.width - x - Sizes.sizeColumn - Sizes.dateColumn - Tokens.spacing.medium * 3

            text: item.modelData.name
            horizontalAlignment: root.grid ? Text.AlignHCenter : Text.AlignLeft
            elide: root.grid ? Text.ElideRight : Text.ElideMiddle
            wrapMode: root.grid ? Text.WrapAtWordBoundaryOrAnywhere : Text.NoWrap
            maximumLineCount: root.grid ? 2 : 1
        }

        StyledText {
            x: item.width - Sizes.dateColumn - Sizes.sizeColumn - Tokens.spacing.medium
            anchors.verticalCenter: parent.verticalCenter
            width: Sizes.sizeColumn
            visible: !root.grid
            text: item.modelData.isDir ? "" : root.sizeText(item.modelData.size)
            color: Colours.palette.m3outline
        }

        StyledText {
            x: item.width - Sizes.dateColumn
            anchors.verticalCenter: parent.verticalCenter
            width: Sizes.dateColumn
            visible: !root.grid
            text: item.modelData.mtime ? Qt.formatDateTime(new Date(item.modelData.mtime * 1000), "d MMM yyyy HH:mm") : ""
            color: Colours.palette.m3outline
        }
    }
}
