pragma Singleton

import Quickshell
import Quickshell.Io

// View, sort and pinned folders, kept across restarts.
Singleton {
    property alias viewMode: adapter.viewMode
    property alias sortKey: adapter.sortKey
    property alias sortReverse: adapter.sortReverse
    property alias showHidden: adapter.showHidden
    property alias pinned: adapter.pinned

    function isPinned(path: string): bool {
        return adapter.pinned.includes(path);
    }

    function pin(paths: var): void {
        const added = paths.filter((p, i) => !isPinned(p) && paths.indexOf(p) === i);
        if (added.length > 0)
            adapter.pinned = [...adapter.pinned, ...added];
    }

    function unpin(path: string): void {
        adapter.pinned = adapter.pinned.filter(p => p !== path);
    }

    FileView {
        path: Quickshell.statePath("settings.json")
        blockLoading: true
        printErrors: false
        // The file picker runs separately, so pick up what it saves.
        watchChanges: true
        onFileChanged: reload()
        onAdapterUpdated: writeAdapter()

        JsonAdapter {
            id: adapter

            property string viewMode: "grid"
            property string sortKey: "name"
            property bool sortReverse
            property bool showHidden
            property var pinned: []
        }
    }
}
