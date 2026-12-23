pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Caelestia
import qs.utils

Singleton {
    id: root

    readonly property string scriptPath: Quickshell.shellPath("scripts/jobs_status.py")
    readonly property string creditsScript: `${Paths.home}/agentrouter-checkin/credits.js`

    property var data: ({})
    property bool loading: false
    property bool refreshingSite: false
    property bool actionRunning: false
    property string error: ""
    property string actionMessage: ""
    property string lastUpdated: ""

    readonly property var ar: (data && data.agentrouter) || ({})
    readonly property var timers: (data && data.timers) || []

    function refresh(): void {
        if (statusProc.running)
            return;
        loading = true;
        statusProc.command = ["python3", scriptPath];
        statusProc.running = true;
    }

    function refreshSite(): void {
        if (siteProc.running)
            return;
        refreshingSite = true;
        actionMessage = "Checking the site…";
        siteProc.command = ["/usr/bin/node", creditsScript, "30", "--json"];
        siteProc.running = true;
    }

    function runService(unit: string): void {
        if (!unit || actionProc.running)
            return;
        actionRunning = true;
        actionMessage = `Starting ${unit}…`;
        actionProc.command = ["systemctl", "--user", "start", unit];
        actionProc.running = true;
    }

    function _statusDone(code: int): void {
        loading = false;
        const text = String(statusOut.text || "").trim();
        if (text.length === 0) {
            error = String(statusErr.text || "").trim() || `jobs_status.py exited ${code}`;
            return;
        }
        try {
            const parsed = JSON.parse(text);
            if (!parsed.ok) {
                error = parsed.error || "jobs status error";
                return;
            }
            data = parsed;
            error = "";
            lastUpdated = new Date().toISOString();
        } catch (e) {
            error = "Invalid jobs status output";
        }
    }

    function _siteDone(code: int): void {
        refreshingSite = false;
        const text = String(siteOut.text || "").trim();
        try {
            const parsed = JSON.parse(text);
            if (parsed.ok) {
                const count = parsed.credits ? parsed.credits.length : 0;
                actionMessage = `Site refreshed: ${count} credits in ${parsed.days} days`;
            } else {
                actionMessage = parsed.error || "Site refresh failed";
            }
        } catch (e) {
            actionMessage = String(siteErr.text || "").trim() || `Site refresh exited ${code}`;
        }
        followUp.restart();
    }

    function _actionDone(code: int): void {
        actionRunning = false;
        const err = String(actionErr.text || "").trim();
        if (code === 0)
            actionMessage = "Job finished";
        else
            actionMessage = err || `Job exited ${code}`;
        followUp.restart();
    }

    Process {
        id: statusProc

        stdout: StdioCollector {
            id: statusOut
        }
        stderr: StdioCollector {
            id: statusErr
        }
        onExited: code => Qt.callLater(() => root._statusDone(code))
    }

    Process {
        id: siteProc

        stdout: StdioCollector {
            id: siteOut
        }
        stderr: StdioCollector {
            id: siteErr
        }
        onExited: code => Qt.callLater(() => root._siteDone(code))
    }

    Process {
        id: actionProc

        stdout: StdioCollector {}
        stderr: StdioCollector {
            id: actionErr
        }
        onExited: code => Qt.callLater(() => root._actionDone(code))
    }

    Timer {
        id: followUp

        interval: 800
        onTriggered: root.refresh()
    }

    Timer {
        interval: 30000
        repeat: true
        running: true
        triggeredOnStart: true
        onTriggered: root.refresh()
    }
}
