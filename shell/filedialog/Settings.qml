pragma Singleton

import Quickshell
import Quickshell.Io

// One view and sort choice for every folder, kept across restarts.
Singleton {
    property alias viewMode: adapter.viewMode
    property alias sortKey: adapter.sortKey
    property alias sortReverse: adapter.sortReverse
    property alias showHidden: adapter.showHidden

    FileView {
        path: Quickshell.statePath("settings.json")
        blockLoading: true
        printErrors: false
        onAdapterUpdated: writeAdapter()

        JsonAdapter {
            id: adapter

            property string viewMode: "grid"
            property string sortKey: "name"
            property bool sortReverse
            property bool showHidden
        }
    }
}
