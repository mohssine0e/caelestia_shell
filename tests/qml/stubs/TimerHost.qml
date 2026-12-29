import Quickshell

Singleton {
    property string state: "/nonexistent"
    property bool doNotDisturb: false
    property bool timerVisible: false
    property int notifications: 0
    function anyTimerVisible() { return timerVisible; }
    function tr(text) { return text; }
    function toast() { notifications++; }
    function dispatch() {}
    function execDetached() {}
}
