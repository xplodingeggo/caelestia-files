pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io

// Runs one JSON-lines helper at a time. Starting a new run drops the old one.
Scope {
    id: root

    property var proc: null

    signal message(data: var)
    signal failed(error: string)

    function run(args: var): void {
        stop();
        proc = component.createObject(root, {
            command: ["python3", Quickshell.shellDir + "/scripts/fsinfo.py", ...args]
        });
    }

    function stop(): void {
        if (proc) {
            const old = proc;
            proc = null;
            old.running = false;
            old.destroy(1000);
        }
    }

    Component {
        id: component

        Process {
            id: process

            running: true
            stdout: SplitParser {
                onRead: line => {
                    if (process === root.proc)
                        root.message(JSON.parse(line));
                }
            }
            stderr: StdioCollector {
                onStreamFinished: {
                    if (process === root.proc && text.trim() !== "")
                        root.failed(text.trim().split("\n").pop());
                }
            }
        }
    }
}
