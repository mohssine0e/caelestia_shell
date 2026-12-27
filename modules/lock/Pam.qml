pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Services.Pam
import Caelestia.Config
import Caelestia.Services

Scope {
    id: root

    enum PamState {
        None,
        Error,
        MaxTries,
        Failed
    }

    required property WlSessionLock lock

    readonly property alias passwd: passwd
    readonly property alias fprint: fprint
    readonly property alias face: face

    // Name of both the PAM config in assets/pam.d and the provider's executable
    readonly property string faceAuthProvider: {
        switch (GlobalConfig.lock.faceAuthProvider) {
        case FaceAuthProvider.Visage:
            return "visage";
        case FaceAuthProvider.Howdy:
        default:
            return "howdy";
        }
    }

    property string lockMessage
    property string passwordErrorMessage: ""
    property int state
    property string buffer
    property bool pendingShutdown: false

    // Face auth retry policy: a failed scan retries once automatically, then
    // stops and waits for the user to try again (Enter on an empty field or a
    // click on the face icon). pam_visage returns PAM_IGNORE for "no face in
    // frame", "no match" and daemon errors, which arrives in Quickshell as
    // PamResult.Error rather than Failed; counting it as a try lets the normal
    // maxFaceAuthTries budget and attempt dots work. maxFaceAuthTries=3 stays
    // under visaged's 5-failures-in-60s lockout.
    property bool faceAutoRetryPending: false
    property bool faceAutoRetried: false
    property bool faceAbortedByUser: false

    signal flashMsg

    function startFace(): void {
        if (!face.canAttempt || face.active)
            return;
        faceAbortedByUser = false;
        faceAutoRetryPending = false;
        faceAutoRetried = false;
        face.start();
    }

    function handleKey(event: KeyEvent): void {
        if (passwd.active)
            return;

        // Trigger face auth on enter while empty buffer
        if (face.canAttempt && !face.active && (event.key === Qt.Key_Enter || event.key === Qt.Key_Return) && buffer.length === 0)
            return startFace(); // Gate on active so double enter still allows empty password

        if (state === Pam.MaxTries)
            return;

        // Abort face auth on pwd input
        if (face.active) {
            faceAbortedByUser = true;
            faceAutoRetryPending = false;
            face.abort();
        }

        if (event.key === Qt.Key_Enter || event.key === Qt.Key_Return) {
            lockMessage = "";
            passwd.start();
        } else if ((event.key === Qt.Key_Backspace || event.key === Qt.Key_U) && (event.modifiers & Qt.ControlModifier)) {
            buffer = "";
        } else if (event.key === Qt.Key_Backspace) {
            buffer = buffer.slice(0, -1);
        } else if (/^[^\x00-\x1F\x7F-\x9F]+$/.test(event.text)) {
            // Allow anything except control characters
            buffer += event.text;
        }
    }

    function restartFprint(): void {
        fprint.reset();
        if (fprint.canAttempt)
            fprint.start();
        else
            fprint.abort();
    }

    function clearTransientState(): void {
        for (const obj of [root, fprint, face])
            if (obj.state !== Pam.MaxTries)
                obj.state = Pam.None;
    }

    PamContext {
        id: passwd

        user: Quickshell.env("USER")
        config: "passwd"
        configDirectory: Quickshell.shellPath("assets/pam.d")

        // Non-prompt messages, e.g. pam_faillock's lockout notice. They are localised, so don't match on the text
        onPamMessage: {
            if (!responseRequired && message)
                root.lockMessage = root.lockMessage ? `${root.lockMessage}\n${message}` : message;
        }

        onResponseRequiredChanged: {
            if (!responseRequired)
                return;

            respond(root.buffer);
            root.buffer = "";
        }

        onCompleted: res => {
            if (res === PamResult.Success) {
                if (root.pendingShutdown) {
                    if (!SessionManager.exec(Config.session.commands.shutdown))
                        Quickshell.execDetached(Config.session.commands.shutdown);
                    return;
                }
                return SessionManager.unlockRequested();
            }

            root.clearTransientState();

            if (res === PamResult.Error)
                root.state = Pam.Error;
            else if (res === PamResult.MaxTries)
                root.state = Pam.MaxTries;
            else if (res === PamResult.Failed)
                root.state = Pam.Failed;

            root.flashMsg();
            pwdStateReset.restart();
        }

        onActiveChanged: {
            if (active)
                root.passwordErrorMessage = "";
        }

        onError: error => {
            root.passwordErrorMessage = PamError.toString(error);
        }
    }

    Timer {
        id: pwdStateReset

        interval: 4000
        onTriggered: {
            if (root.state !== Pam.MaxTries)
                root.state = Pam.None;
        }
    }

    Timer {
        id: faceRetryTimer

        interval: 700
        onTriggered: {
            if (root.faceAutoRetryPending && !root.faceAbortedByUser && root.lock.secure
                && face.canAttempt && !face.active && !root.passwd.active && root.buffer.length === 0) {
                root.faceAutoRetryPending = false;
                face.start();
            } else {
                root.faceAutoRetryPending = false;
            }
        }
    }

    ManualPamContext {
        id: fprint

        config: "fprint"
        availCommand: ["sh", "-c", "fprintd-list $USER"]
        retryOnFail: true
        enabled: GlobalConfig.lock.enableFprint
        maxTries: GlobalConfig.lock.maxFprintTries
        onAvailProcExited: root.restartFprint()
    }

    ManualPamContext {
        id: face

        config: root.faceAuthProvider
        availCommand: ["sh", "-c", `command -v ${root.faceAuthProvider}`]
        enabled: GlobalConfig.lock.enableFaceAuth
        maxTries: GlobalConfig.lock.maxFaceAuthTries
    }

    Connections {
        function onResumed(): void {
            if (face.canAttempt && !face.active && GlobalConfig.lock.triggerFaceAuthOnWake)
                root.startFace();
        }

        target: SessionManager
    }

    Connections {
        function onSecureChanged(): void {
            if (root.lock.secure) {
                fprint.checkAvailable();
                face.checkAvailable();
                fprint.reset();
                face.reset();
                root.faceAbortedByUser = false;
                root.faceAutoRetryPending = false;
                root.faceAutoRetried = false;
                root.buffer = "";
                root.state = Pam.None;
                root.lockMessage = "";
            }
        }

        function onUnlock(): void {
            faceAbortedByUser = true;
            faceAutoRetryPending = false;
            faceAutoRetried = false;
            faceRetryTimer.stop();
            fprint.abort();
            face.abort();
            passwd.abort();
        }

        target: root.lock
    }

    Connections {
        function onEnableFprintChanged(): void {
            root.restartFprint();
        }

        function onEnableFaceAuthChanged(): void {
            if (!GlobalConfig.lock.enableFaceAuth && face.active)
                face.abort();
            else if (root.lock.secure)
                face.checkAvailable();
        }

        function onFaceAuthProviderChanged(): void {
            if (face.active)
                face.abort();
            if (root.lock.secure)
                face.checkAvailable();
        }

        target: GlobalConfig.lock
    }

    component ManualPamContext: Scope {
        id: ctx

        required property bool enabled
        required property int maxTries
        property alias config: pam.config
        property alias availCommand: availProc.command
        property bool retryOnFail

        property bool available
        property int tries
        property int errorTries
        property int state
        readonly property bool canAttempt: available && enabled && root.lock.secure && tries < maxTries

        readonly property alias active: pam.active
        property string message: ""
        property string errorMessage: ""

        signal availProcExited(code: int)

        function checkAvailable(): void {
            if (enabled)
                availProc.running = true;
            else
                available = false;
        }

        function start(): void {
            pam.start();
        }

        function abort(): void {
            pam.abort();
        }

        function reset(): void {
            tries = 0;
            errorTries = 0;
            state = Pam.None;
        }

        PamContext {
            id: pam

            user: Quickshell.env("USER")
            configDirectory: Quickshell.shellPath("assets/pam.d")

            onCompleted: res => {
                if (!ctx.available)
                    return;

                if (res === PamResult.Success) {
                    root.faceAbortedByUser = false;
                    return SessionManager.unlockRequested();
                }

                root.clearTransientState();

                if (res === PamResult.Error) {
                    if (ctx.config === root.faceAuthProvider) {
                        // pam_visage returns PAM_IGNORE for no face, no match and
                        // daemon errors, so treat it as one used face try. Retry
                        // once automatically; after that stop and wait for the
                        // user to try again (Enter / click on the face icon).
                        ctx.tries++;
                        if (!root.faceAutoRetried && !root.faceAbortedByUser
                            && ctx.tries < ctx.maxTries && root.lock.secure
                            && ctx.canAttempt && !root.passwd.active && root.buffer.length === 0) {
                            root.faceAutoRetried = true;
                            root.faceAutoRetryPending = true;
                            ctx.state = Pam.None;
                            faceRetryTimer.restart();
                            return;
                        }
                        root.faceAutoRetryPending = false;
                        ctx.state = ctx.tries >= ctx.maxTries ? Pam.MaxTries : Pam.Failed;
                        ctx.abort();
                        root.flashMsg();
                        stateReset.restart();
                        return;
                    }
                    ctx.state = Pam.Error;
                    ctx.errorTries++;
                    // Password errors are retried quickly.
                    if (ctx.errorTries < 5) {
                        abort();
                        errorRetry.restart();
                    }
                } else if (res === PamResult.MaxTries || res === PamResult.Failed) {
                    ctx.tries++;
                    if (ctx.tries < ctx.maxTries) {
                        ctx.state = Pam.Failed;
                        if (ctx.retryOnFail)
                            start();
                    } else {
                        ctx.state = Pam.MaxTries;
                        abort();
                    }
                }

                root.flashMsg();
                stateReset.restart();
            }

            onActiveChanged: {
                if (active) {
                    ctx.message = "";
                    ctx.errorMessage = "";
                }
            }

            onPamMessage: {
                if (!responseRequired && message)
                    ctx.message = ctx.message ? `${ctx.message}\n${message}` : message;
            }

            onError: error => {
                ctx.errorMessage = PamError.toString(error);
            }
        }

        Timer {
            id: errorRetry

            interval: 800
            onTriggered: pam.start()
        }

        Timer {
            id: stateReset

            interval: 4000
            onTriggered: {
                if (ctx.state !== Pam.MaxTries)
                    ctx.state = Pam.None;
                ctx.errorTries = 0;
            }
        }

        Process {
            id: availProc

            onExited: code => {
                ctx.available = code === 0;
                ctx.availProcExited(code);
            }
        }
    }
}
