pragma Singleton

import Quickshell
import Quickshell.Io

// Video thumbnails, made one at a time by scripts/thumb.py.
Singleton {
    id: root

    property var ready: ({})
    property var asked: ({})
    property var waiting: ({})

    function key(entry: var): string {
        return `${entry.mtime}:${entry.path}`;
    }

    function request(entry: var): void {
        const id = key(entry);
        if (asked[id] || entry.path.includes("\n"))
            return;
        asked[id] = true;
        waiting[entry.path] = id;
        worker.write(entry.path + "\n");
    }

    Process {
        id: worker

        running: true
        stdinEnabled: true
        command: ["python3", Quickshell.shellDir + "/scripts/thumb.py"]
        stdout: SplitParser {
            onRead: line => {
                const data = JSON.parse(line);
                if (data.thumb !== "")
                    root.ready = Object.assign({}, root.ready, {[root.waiting[data.path]]: data.thumb});
            }
        }
    }
}
