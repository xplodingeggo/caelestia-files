//@ pragma Env QS_NO_RELOAD_POPUP=1
//@ pragma DefaultEnv QS_DROP_EXPENSIVE_FONTS=1

import "components/filedialog"
import QtQml.Models
import QtQuick
import Quickshell
import Quickshell.Io

// Caelestia Files: file explorer and file picker, driven by IPC.
// Used by the portal backend and by the caelestia-files launcher.
// Result contract: the chosen absolute paths are written, NUL-separated, to the
// outfile given to open(); an empty file means the dialog was cancelled.
ShellRoot {
    id: root

    property string pendingOut: ""

    // Writes NUL-separated paths with sh, so the file is created even when cancelled.
    function finish(paths: var): void {
        if (root.pendingOut !== "") {
            Quickshell.execDetached(["sh", "-c", 'out=$1; shift; if [ $# -eq 0 ]; then : > "$out"; else printf "%s\\0" "$@" > "$out"; fi', "sh", root.pendingOut, ...paths]);
            root.pendingOut = "";
        }
    }

    FileDialog {
        id: picker

        onAccepted: paths => root.finish(paths)
        onRejected: root.finish([])
    }

    // One entry per explorer window. Clipboard and undo history are shared.
    ListModel {
        id: windows
    }

    Instantiator {
        model: windows

        delegate: FileDialog {
            required property int index
            required property string folder

            explorer: true
            title: "Files"
            startPath: folder
            Component.onCompleted: open()
            // Removing the entry destroys this loader, so wait until it is done closing.
            onRejected: Qt.callLater(row => windows.remove(row), index)
        }
    }

    IpcHandler {
        target: "files"

        // path: absolute directory, or "" for home. Always opens a new window.
        function open(path: string): void {
            windows.append({
                folder: path === "" ? Quickshell.env("HOME") : path
            });
        }
    }

    IpcHandler {
        target: "picker"

        // filters: comma-separated extensions, e.g. "png,jpg" or "*"
        function open(title: string, filters: string, cwdPath: string, outFile: string, multiple: bool): void {
            root.finish([]); // cancel a request this one replaces
            root.pendingOut = outFile;
            picker.title = title !== "" ? title : "Select a file";
            picker.filters = filters === "" || filters === "*" ? ["*"] : filters.split(",").map(f => f.trim());
            picker.filterLabel = picker.filters.includes("*") ? "All files" : "Matching files";
            picker.multiple = multiple;
            picker.startPath = cwdPath !== "" ? cwdPath : Quickshell.env("HOME");
            picker.open();
        }
    }
}
