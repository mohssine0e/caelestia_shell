import Quickshell

PersistentProperties {
    required property ShellScreen modelData

    // Drawer screen state
    property bool bar
    property bool osd
    property bool session
    property bool launcher
    property bool dashboard
    property bool utilities
    property bool sidebar
    property bool tasks
    property bool timer
    property bool assistant
    property bool quickNote
    property string notesMode: "capture"
    property bool project

    // Timer mini (pill HUD) state — persisted
    property real timerX: 0
    property real timerY: 0

    // Dashboard state
    property int dashboardTab
    property date dashboardDate: new Date()
    property bool dashboardNeedsFocus: false
    property bool lyricsOverlayEnabled: true
    property bool dancingNotesEnabled: true
    property bool verticalVisualiserEnabled: true

    // Media popout state
    property bool mediaPopout: false
}
