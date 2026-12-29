import QtQml

QtObject {
    property string path
    property bool atomicWrites
    property bool blockWrites
    property bool printErrors
    property string contents: ""
    signal loaded()
    function text() { return contents; }
    function setText(value) { contents = value; }
}
