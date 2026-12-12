pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io

// Clipboard, running jobs and undo history, shared by every dialog window.
// The work is done by scripts/fileop.py, which never overwrites anything.
Singleton {
    id: root

    // Mirrors the system clipboard, so files copied in other apps can be pasted here.
    property list<string> clipboard: []
    property bool cutting
    property string error: ""
    property var jobs: []
    property var history: []
    // Our own cut: a plain uri list cannot carry that flag, so it is remembered here.
    property list<string> ownCut: []

    signal finished

    function uri(path: string): string {
        return "file://" + path.split("/").map(encodeURIComponent).join("/");
    }

    function offer(paths: var): void {
        clipboard = paths;
        Quickshell.execDetached(["wl-copy", "-t", "text/uri-list", paths.map(uri).join("\r\n")]);
    }

    function copy(paths: var): void {
        if (paths.length === 0)
            return;
        ownCut = [];
        cutting = false;
        offer(paths);
    }

    function cut(paths: var): void {
        if (paths.length === 0)
            return;
        ownCut = paths;
        cutting = true;
        offer(paths);
    }

    function paste(dir: string): void {
        if (clipboard.length === 0)
            return;
        run([cutting ? "move" : "copy", dir, ...clipboard], cutting ? "Moving" : "Copying");
        if (cutting) {
            ownCut = [];
            clipboard = [];
            cutting = false;
            Quickshell.execDetached(["wl-copy", "--clear"]);
        }
    }

    Query {
        id: clipboardQuery

        Component.onCompleted: run(["clipboard"])
        onMessage: data => {
            const ours = root.ownCut.length > 0 && root.ownCut.join("\n") === data.paths.join("\n");
            if (!ours)
                root.ownCut = [];
            root.clipboard = data.paths;
            root.cutting = ours || data.cut;
        }
    }

    // Prints a line every time the clipboard changes.
    Process {
        running: true
        command: ["wl-paste", "--watch", "echo", "changed"]
        stdout: SplitParser {
            onRead: clipboardQuery.run(["clipboard"])
        }
    }

    function undo(): void {
        if (history.length === 0)
            return;
        const steps = history[history.length - 1];
        history = history.slice(0, -1);
        run(["undo", JSON.stringify(steps)], "Undoing");
    }

    function run(args: var, label: string): void {
        root.error = "";
        const job = component.createObject(root, {
            label: label ?? "Working",
            command: ["python3", Quickshell.shellDir + "/scripts/fileop.py", ...args]
        });
        jobs = [...jobs, job];
    }

    Component {
        id: component

        Process {
            id: process

            property string label
            property real done
            property real total

            running: true
            stdout: SplitParser {
                onRead: line => {
                    const data = JSON.parse(line);
                    if (data.undo === undefined) {
                        process.done = data.done;
                        process.total = data.total;
                    } else if (data.undo.length > 0) {
                        root.history = [...root.history.slice(-49), data.undo];
                    }
                }
            }
            stderr: StdioCollector {
                onStreamFinished: {
                    if (text.trim() !== "")
                        root.error = text.trim();
                }
            }
            onExited: {
                root.jobs = root.jobs.filter(j => j !== process);
                root.finished();
                process.destroy(1000);
            }
        }
    }
}
