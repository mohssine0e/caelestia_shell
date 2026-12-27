pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Caelestia
import qs.services

// Saves a selection from the Assistant HUD as a capture file in the notes inbox.
// The notes window and the AI organize flow live in modules/notes/.
Singleton {
    id: root

    readonly property string scriptPath: Quickshell.shellPath("scripts/notes_files.py")

    signal assistantSelectionSaved(var note, string clientToken)
    signal assistantSelectionSaveFailed(string message, string clientToken)

    property var _queue: []
    property var _active: ({})
    property string _output: ""

    function saveAssistantSelection(rawContent, clientToken): bool {
        const text = String(rawContent || "").replace(/\u2029/g, "\n").trim();
        if (!text)
            return false;
        const queue = root._queue.slice();
        queue.push({ text: text, client_token: String(clientToken || "") });
        root._queue = queue;
        root._startNextSave();
        return true;
    }

    function _startNextSave(): void {
        if (saveProc.running || root._queue.length === 0)
            return;
        const queue = root._queue.slice();
        root._active = queue.shift();
        root._queue = queue;
        root._output = "";
        saveProc.running = true;
    }

    Process {
        id: saveProc

        command: ["python3", root.scriptPath, "capture"]
        stdinEnabled: true
        onStarted: write(JSON.stringify({ text: root._active.text }) + "\n")
        stdout: SplitParser {
            onRead: data => root._output += data
        }
        onExited: exitCode => {
            const request = root._active;
            let result = ({});
            try {
                result = JSON.parse(root._output || "{}");
            } catch (e) {
                result = ({ success: false });
            }
            root._output = "";
            if (exitCode === 0 && result.success && result.capture) {
                root.assistantSelectionSaved(result.capture, request.client_token || "");
                Toaster.toast(qsTr("Saved to Notes"), qsTr("Capture saved to the Inbox."), "note_add");
            } else {
                const message = result.error || qsTr("The selection could not be saved.");
                root.assistantSelectionSaveFailed(message, request.client_token || "");
                Toaster.toast(qsTr("Notes"), message, "error");
            }
            Qt.callLater(() => root._startNextSave());
        }
    }
}
