pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Services.Notifications
import Caelestia
import Caelestia.Config
import Caelestia.I18n
import Caelestia.Models
import Caelestia.State
import "../utils/scripts/notifications.js" as Policy
import qs.components.misc
import qs.services

Singleton {
    id: root

    readonly property alias store: store
    readonly property alias list: store.notifs
    readonly property alias groups: store.groups

    readonly property var recent: new Map()
    property var pausedApps: new Map()

    function isPaused(name: string): bool {
        return pausedApps.get(Policy.appKey(name)) > Date.now();
    }

    function togglePause(name: string): void {
        const app = Policy.appKey(name);
        if (!app)
            return;
        if (isPaused(name))
            pausedApps.delete(app);
        else
            pausedApps.set(app, Date.now() + Policy.pauseMs);
        recent.delete(app);
        refreshPauses();
    }

    function resumeAllApps(): void {
        pauseExpiry.stop();
        pausedApps = new Map();
    }

    function refreshPauses(): void {
        const now = Date.now();
        const active = new Map();
        let next = Infinity;
        pausedApps.forEach((until, app) => {
            if (until > now) {
                active.set(app, until);
                next = Math.min(next, until);
            }
        });
        pausedApps = active;
        pauseExpiry.stop();
        if (active.size) {
            pauseExpiry.interval = Math.max(1, next - now);
            pauseExpiry.start();
        }
    }

    Timer {
        id: pauseExpiry
        onTriggered: root.refreshPauses()
    }

    Timer {
        id: forgetRecent
        interval: Policy.repeatMs
        onTriggered: root.recent.clear()
    }

    function hasFullscreen(): bool {
        for (const monitor of Hypr.monitors.values) {
            if (monitor?.activeWorkspace?.toplevels.values.some(t => t.lastIpcObject.fullscreen > 1))
                return true;
        }
        return false;
    }

    function shouldShowPopup(): bool {
        if (PersistentState.doNotDisturb || ShellState.anySidebarOpen())
            return false;
        if (GlobalConfig.notifs.fullscreen === NotifsFullscreen.Off && hasFullscreen())
            return false;
        return true;
    }

    // Keep the GNOME/legacy notification DND state in sync with the shell's DND flag.
    function syncGsettingsDnd(): void {
        const dnd = PersistentState.doNotDisturb;
        Quickshell.execDetached(["gsettings", "set", "org.gnome.desktop.sound", "event-sounds", dnd ? "false" : "true"]);
        Quickshell.execDetached(["gsettings", "set", "org.gnome.desktop.notifications", "show-banners", dnd ? "false" : "true"]);
        Quickshell.execDetached(["gsettings", "set", "org.erikreider.swaync", "dnd-state", dnd ? "true" : "false"]);
    }

    Component.onCompleted: root.syncGsettingsDnd()

    Connections {
        function onDoNotDisturbChanged(): void {
            root.syncGsettingsDnd();

            if (!GlobalConfig.utilities.toasts.dndChanged)
                return;

            if (PersistentState.doNotDisturb)
                Toaster.toast(Tr.tr("Do not disturb enabled"), Tr.tr("Popup notifications and sounds are silenced"), "do_not_disturb_on");
            else
                Toaster.toast(Tr.tr("Do not disturb disabled"), Tr.tr("Popup notifications and sounds are enabled"), "do_not_disturb_off");
        }

        target: PersistentState
    }

    NotifStore {
        id: store
    }

    NotificationServer {
        id: server

        keepOnReload: false
        actionsSupported: true
        bodyHyperlinksSupported: true
        bodyImagesSupported: true
        bodyMarkupSupported: true
        imageSupported: true
        persistenceSupported: true
        extraHints: ["x-caelestia-actions"]

        onNotification: notif => {
            const popup = root.shouldShowPopup() && Policy.offer(root.recent, root.pausedApps, notif, NotificationUrgency.Critical, Date.now());
            store.add(notif, popup);
            if (popup && root.recent.size)
                forgetRecent.restart();
            if (PersistentState.doNotDisturb)
                Audio.duckNotificationApp(String(notif.appName ?? ""))
        }
    }

    // qmllint disable unresolved-type
    CustomShortcut {
        // qmllint enable unresolved-type
        name: "clearNotifs"
        description: "Clear all notifications"
        onPressed: store.clear()
    }

    // qmllint disable unresolved-type
    CustomShortcut {
        // qmllint enable unresolved-type
        name: "toggleDnd"
        description: "Toggle do not disturb"
        onPressed: {
            PersistentState.doNotDisturb = !PersistentState.doNotDisturb;
        }
    }

    InternalIpc.Handler {
        function clear(): void {
            store.clear();
        }

        function isDndEnabled(): bool {
            return PersistentState.doNotDisturb;
        }

        function toggleDnd(): void {
            PersistentState.doNotDisturb = !PersistentState.doNotDisturb;
        }

        function enableDnd(): void {
            PersistentState.doNotDisturb = true;
        }

        function disableDnd(): void {
            PersistentState.doNotDisturb = false;
        }

        target: "notifs"
    }
}
