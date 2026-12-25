pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Caelestia.Config
import Caelestia.I18n
import qs.components
import qs.services

Scope {
    Variants {
        model: Screens.screens

        LazyLoader {
            id: loader

            required property ShellScreen modelData

            activeAsync: true

            FloatingWindow {
                id: win

                readonly property ScreenState st: ShellState.forScreen(loader.modelData)
                readonly property int preferredWidth: Math.min(960, Math.round(loader.modelData.width * 0.94))
                readonly property int preferredHeight: Math.min(660, Math.round(loader.modelData.height * 0.9))

                function closeWindow(): void {
                    if (win.st)
                        win.st.notes = false;
                }

                function resetWindowSize(): void {
                    win.width = win.preferredWidth;
                    win.height = win.preferredHeight;
                }

                screen: loader.modelData
                visible: win.st?.notes ?? false
                title: qsTr("Notes")
                color: "transparent"
                surfaceFormat.opaque: false

                implicitWidth: preferredWidth
                implicitHeight: preferredHeight
                minimumSize.width: Math.min(600, Math.round(loader.modelData.width * 0.8))
                minimumSize.height: Math.min(400, Math.round(loader.modelData.height * 0.6))
                maximumSize.width: Math.round(loader.modelData.width * 0.96)
                maximumSize.height: Math.round(loader.modelData.height * 0.92)

                contentItem.Config.screen: loader.modelData.name
                contentItem.Tokens.screen: loader.modelData.name

                onClosed: win.closeWindow()

                onVisibleChanged: {
                    if (visible) {
                        win.resetWindowSize();
                        Qt.callLater(() => reviewView.forceActiveFocus());
                    }
                }

                NotesView {
                    id: reviewView

                    anchors.fill: parent
                    onCloseRequested: win.closeWindow()
                    onMoveRequested: win.startSystemMove()
                }
            }
        }
    }
}
