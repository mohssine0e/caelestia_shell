import QtQuick
import Quickshell
import Caelestia
import Caelestia.Config
import Caelestia.Scheme
import Caelestia.State
import qs.components.misc
import qs.services
import qs.modules.nexus

Scope {
    id: root

    property bool launcherInterrupted
    readonly property bool hasFullscreen: Hypr.hasFullscreenWindow(Hypr.focusedMonitor)

    function toggleNotesWindow(mode: string): void {
        const st = ShellState.forActive() ?? ShellState.states[0];
        if (!st) return;
        if (st.quickNote && st.notesMode === mode) {
            st.quickNote = false;
        } else {
            st.notesMode = mode;
            st.quickNote = true;
        }
    }

    function openNotesWindow(mode: string): void {
        const st = ShellState.forActive() ?? ShellState.states[0];
        if (!st) return;
        st.notesMode = mode;
        st.quickNote = true;
    }

    // qmllint disable unresolved-type
    CustomShortcut {
        // qmllint enable unresolved-type
        name: "nexus"
        description: "Open nexus"
        onPressed: WindowFactory.create()
    }

    // qmllint disable unresolved-type
    CustomShortcut {
        // qmllint enable unresolved-type
        name: "showall"
        description: "Toggle launcher, dashboard and osd"
        onPressed: {
            if (root.hasFullscreen)
                return;
            const v = ShellState.forActive();
            v.launcher = v.dashboard = v.osd = v.utilities = !(v.launcher || v.dashboard || v.osd || v.utilities);
        }
    }

    // qmllint disable unresolved-type
    CustomShortcut {
        // qmllint enable unresolved-type
        name: "dashboard"
        description: "Toggle dashboard"
        onPressed: {
            if (root.hasFullscreen)
                return;
            const screenState = ShellState.forActive();
            screenState.dashboard = !screenState.dashboard;
        }
    }

    // qmllint disable unresolved-type
    CustomShortcut {
        // qmllint enable unresolved-type
        name: "session"
        description: "Toggle session menu"
        onPressed: {
            if (root.hasFullscreen)
                return;
            const screenState = ShellState.forActive();
            screenState.session = !screenState.session;
        }
    }

    // qmllint disable unresolved-type
    CustomShortcut {
        // qmllint enable unresolved-type
        name: "launcher"
        description: "Toggle launcher"
        onPressed: root.launcherInterrupted = false
        onReleased: {
            if (!root.launcherInterrupted && !root.hasFullscreen) {
                const screenState = ShellState.forActive();
                screenState.launcher = !screenState.launcher;
            }
            root.launcherInterrupted = false;
        }
    }

    // qmllint disable unresolved-type
    CustomShortcut {
        // qmllint enable unresolved-type
        name: "launcherInterrupt"
        description: "Interrupt launcher keybind"
        onPressed: root.launcherInterrupted = true
    }

    // qmllint disable unresolved-type
    CustomShortcut {
        // qmllint enable unresolved-type
        name: "sidebar"
        description: "Toggle sidebar"
        onPressed: {
            if (root.hasFullscreen)
                return;
            const screenState = ShellState.forActive();
            if (!screenState || !Config.forScreen(screenState.modelData.name).sidebar.enabled)
                return;
            screenState.sidebar = !screenState.sidebar;
        }
    }

    // qmllint disable unresolved-type
    CustomShortcut {
        // qmllint enable unresolved-type
        name: "utilities"
        description: "Toggle utilities"
        onPressed: {
            if (root.hasFullscreen)
                return;
            const screenState = ShellState.forActive();
            screenState.utilities = !screenState.utilities;
        }
    }

    // qmllint disable unresolved-type
    CustomShortcut {
        // qmllint enable unresolved-type
        name: "tasks"
        description: "Toggle tasks"
        onPressed: {
            if (root.hasFullscreen)
                return;
            const screenState = ShellState.forActive();
            screenState.tasks = !screenState.tasks;
        }
    }

    CustomShortcut {
        name: "project"
        description: "Toggle display projection picker"
        onPressed: {
            const screenState = ShellState.forActive();
            if (screenState)
                screenState.project = !screenState.project;
        }
    }

    CustomShortcut {
        name: "timer"
        description: "Toggle pomodoro timer"
        onPressed: {
            if (root.hasFullscreen)
                return;
            const screenState = ShellState.forActive();
            screenState.timer = !screenState.timer;
        }
    }

    CustomShortcut {
        name: "screenshotScreen"
        description: "Take a screen screenshot"
        onPressed: Quickshell.execDetached(["caelestia", "screenshot", "screen", "-c"])
    }

    CustomShortcut {
        name: "screenshot"
        description: "Take a region screenshot"
        onPressed: Quickshell.execDetached(["caelestia", "screenshot", "region", "-c"])
    }

    CustomShortcut {
        name: "screenshotFreeze"
        description: "Take a region screenshot (frozen screen)"
        onPressed: Quickshell.execDetached(["caelestia", "screenshot", "region", "-c"])
    }

    InternalIpc.Handler {
        function toggle(drawer: string): void {
            if (list().split("\n").includes(drawer)) {
                if (root.hasFullscreen && ["launcher", "session", "dashboard"].includes(drawer))
                    return;
                const screenState = ShellState.forActive();
                screenState[drawer] = !screenState[drawer];
            } else {
                console.warn(lc, `Drawer "${drawer}" does not exist`);
            }
        }

        function list(): string {
            const screenState = ShellState.forActive();
            return Object.keys(screenState).filter(k => typeof screenState[k] === "boolean").join("\n");
        }

        function isOpen(drawer: string): string {
            const screenState = ShellState.forActive();
            if (typeof screenState[drawer] !== "boolean")
                return "unknown";
            return screenState[drawer] ? "1" : "0";
        }

        target: "drawers"
    }

    // qmllint disable unresolved-type
    CustomShortcut {
        // qmllint enable unresolved-type
        name: "assistant"
        description: "Toggle reading assistant"
        onPressed: Assistant.toggle()
    }

    // qmllint disable unresolved-type
    CustomShortcut {
        // qmllint enable unresolved-type
        name: "quickNote"
        description: "Capture a quick note"
        onPressed: root.toggleNotesWindow("capture")
    }

    // qmllint disable unresolved-type
    CustomShortcut {
        // qmllint enable unresolved-type
        name: "notesView"
        description: "Review quick notes"
        onPressed: root.toggleNotesWindow("review")
    }

    InternalIpc.Handler {
        function open(): void {
            WindowFactory.create();
        }

        target: "nexus"
    }

    InternalIpc.Handler {
        function trigger(): void {
            Assistant.trigger();
        }

        function setView(view: string): void {
            const st = ShellState.forActive() ?? ShellState.states[0];
            if (st && !st.assistant) st.assistant = true;
            Assistant.requestedView = view;
        }

        function toggle(): void {
            Assistant.toggle();
        }

        function toggleQuickNote(): void {
            root.toggleNotesWindow("capture");
        }

        function toggleNotes(): void {
            root.toggleNotesWindow("review");
        }

        function startGauntlet(cardId: string): void {
            const st = ShellState.forActive() ?? ShellState.states[0];
            if (st && !st.assistant) st.assistant = true;
            if (cardId && cardId.length > 0) {
                Memory.startChallenge(cardId);
            } else {
                Memory.startDailyGauntlet();
            }
        }

        target: "assistant"
    }

    InternalIpc.Handler {
        function toggle(): void {
            root.toggleNotesWindow("capture");
        }

        function open(): void {
            root.openNotesWindow("capture");
        }

        function review(): void {
            root.openNotesWindow("review");
        }

        target: "notes"
    }

    InternalIpc.Handler {
        function info(title: string, message: string, icon: string): void {
            Toaster.toast(title, message, icon, Toast.Info);
        }

        function success(title: string, message: string, icon: string): void {
            Toaster.toast(title, message, icon, Toast.Success);
        }

        function warn(title: string, message: string, icon: string): void {
            Toaster.toast(title, message, icon, Toast.Warning);
        }

        function error(title: string, message: string, icon: string): void {
            Toaster.toast(title, message, icon, Toast.Error);
        }

        target: "toaster"
    }

    InternalIpc.Handler {
        function random(): void {
            Wallpapers.setRandom();
        }

        function pause(): void {
            PersistentState.wallpaperPlaying = false;
        }

        function play(): void {
            PersistentState.wallpaperPlaying = true;
        }

        function togglePlaying(): void {
            PersistentState.wallpaperPlaying = !PersistentState.wallpaperPlaying;
        }

        function isPlaying(): bool {
            return PersistentState.wallpaperPlaying;
        }

        target: "wallpaper"
    }

    LoggingCategory {
        id: lc

        name: "caelestia.qml.shortcuts"
        defaultLogLevel: LoggingCategory.Info
    }
}
