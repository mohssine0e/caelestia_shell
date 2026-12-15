import QtQml

// Test stand-in for Quickshell.Io.Process: records the command, never runs
// anything. Mirrors the members the services actually use (stdinEnabled,
// write(), the started signal) so the service under test can be instantiated.
QtObject {
    property var command: []
    property bool stdinEnabled: false
    property bool running: false
    property QtObject stdout

    signal started
    signal exited(int exitCode)

    function write(data) {}
}
