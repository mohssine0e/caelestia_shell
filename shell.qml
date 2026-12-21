//@ pragma Env QS_CRASHREPORT_URL=https://github.com/caelestia-dots/shell/issues/new?template=crash.yml
//@ pragma Env QML_IMPORT_PATH=/home/mohssine/.config/quickshell/caelestia/build/qml
//@ pragma DefaultEnv QS_NO_RELOAD_POPUP=1
//@ pragma DefaultEnv QS_DROP_EXPENSIVE_FONTS=1
//@ pragma DefaultEnv QSG_RENDER_LOOP=threaded
//@ pragma DefaultEnv QT_QUICK_FLICKABLE_WHEEL_DECELERATION=5000

import "modules"
import "modules/drawers"
import "modules/background"
import "modules/areapicker"
import "modules/lock"
import "modules/timer"
import "modules/assistant"
import "modules/notes"
import "modules/project"
import QtQuick
import Quickshell
import Caelestia.Config
import qs.services
import qs.modules.background
import qs.modules.drawers
import qs.modules.lock
import qs.daemons

ShellRoot {
    id: root

    settings.watchFiles: false

    Component.onCompleted: {
        // Force certain singletons to load on shell init instead of lazily
        Notifs;
        Players;
        Brightness;
        LibConfig;
        BetterLyrics;
        LyricsSource;
        PrayerTimes;

        if (GlobalConfig.utilities.vpn.enabled)
            VPN;
    }

    FontLoader {
        source: Quickshell.shellPath("assets/google-sans-flex/GoogleSansFlex-VariableFont_GRAD,ROND,opsz,slnt,wdth,wght.ttf")
    }

    Binding {
        target: ShellState
        property: "shellRoot"
        value: root
    }

    // Modules
    Background {}
    Drawers {}
    AreaPicker {}
    TimerFloating {}
    AssistantFloating {}
    QuickNote {}
    ProjectMenu {}

    Loader {
        active: Config.lock.enabled
        sourceComponent: Lock {}
    }

    // Daemons
    Shortcuts {}
    IpcReceiver {}
    BatteryMonitor {}
    BlurController {}
    GameMode {}
    IdleInhibit {}
    IdleMonitors {}
}
