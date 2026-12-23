import QtQuick
import Quickshell
import Quickshell.Io

// Back up an unreadable store before the service replaces it.
// `writesAllowed` stays false while the backup is pending or failed.
QtObject {
    id: root

    property string storePath: ""
    property string state: "healthy" // healthy | backing_up | backed_up | backup_failed
    property string backupPath: ""
    property string error: ""

    readonly property bool writesAllowed: state === "healthy" || state === "backed_up"
    readonly property string guardPath: Quickshell.env("HOME") + "/.config/quickshell/caelestia/scripts/store_guard.py"

    signal backedUp()
    signal backupFailed()

    function markCorrupt(): void {
        if (root.state === "backing_up") return
        if (!root.storePath) {
            root.error = "No store path"
            root.state = "backup_failed"
            root.backupFailed()
            return
        }
        root.error = ""
        root.backupPath = ""
        root.state = "backing_up"
        proc.command = ["python3", root.guardPath, root.storePath]
        proc.running = true
    }

    property Process proc: Process {
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const r = JSON.parse(text.trim())
                    if (r.status === "corrupt" && r.backup_path) {
                        root.backupPath = r.backup_path
                        root.state = "backed_up"
                        root.backedUp()
                    } else if (r.status === "missing" || r.status === "ok") {
                        root.state = "healthy"
                    } else {
                        root.error = r.error || "Could not back up the unreadable file."
                        root.state = "backup_failed"
                        root.backupFailed()
                    }
                } catch (e) {
                    root.error = "Could not verify the backup."
                    root.state = "backup_failed"
                    root.backupFailed()
                }
            }
        }
        onExited: (code) => {
            if (code !== 0 && root.state === "backing_up") {
                root.error = "The backup helper could not complete."
                root.state = "backup_failed"
                root.backupFailed()
            }
        }
    }
}
