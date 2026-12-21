pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Caelestia.Config
import Caelestia.Scheme as Scheme
import qs.utils

// Compatibility wrapper around the C++ Wallpapers module (Caelestia.Scheme),
// preserving the existing shell QML API (list/query, preview/stopPreview, etc).
Searcher {
    id: root

    readonly property string current: Scheme.Wallpapers.current
    readonly property string actualCurrent: Scheme.Wallpapers.currentCommitted
    readonly property bool showPreview: !Scheme.Wallpapers.committed
    property bool previewColourLock: false

    function getCategoryFor(w): string {
        const base = String(LibConfig.wallpapersDir || "");
        let category = String(w.parentDir || "").slice(base.length + 1);
        if (category.includes("/"))
            category = category.slice(0, category.indexOf("/"));
        return category;
    }

    function setRandom(): void {
        Scheme.Wallpapers.setRandom();
    }

    function setWallpaper(path: string): void {
        Scheme.Wallpapers.setWallpaper(path);
    }

    function preview(path: string): void {
        Scheme.Wallpapers.setWallpaper(path, false);
    }

    function stopPreview(): void {
        Scheme.Wallpapers.reset();
        Scheme.Colours.reset();
    }

    list: Scheme.Wallpapers.model.entries
    key: "relativePath"
    useFuzzy: GlobalConfig.launcher.useFuzzy.wallpapers
    extraOpts: useFuzzy ? ({}) : ({
            forward: false
        })

    IpcHandler {
        function get(): string {
            return root.actualCurrent;
        }

        function set(path: string): void {
            root.setWallpaper(path);
        }

        function list(): string {
            return root.list.map(w => w.path).join("\n");
        }

        target: "wallpaper"
    }
}
