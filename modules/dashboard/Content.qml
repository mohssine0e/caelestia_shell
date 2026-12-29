pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import Caelestia
import Caelestia.Config
import Caelestia.I18n
import qs.components
import qs.components.filedialog
import qs.services
import qs.modules.tasks as TaskViews

Item {
    id: root

    required property ScreenState screenState
    required property FileDialog facePicker

    readonly property var dashboardTabs: {
        const allTabs = [
            {
                key: "dashboard",
                component: dashComponent,
                iconName: "dashboard",
                text: Tr.tr("Dashboard"),
                enabled: Config.dashboard.showDashboard
            },
            {
                key: "tasks",
                component: tasksComponent,
                iconName: "task_alt",
                text: Tr.tr("Tasks"),
                enabled: true
            },
            {
                key: "media",
                component: mediaComponent,
                iconName: "queue_music",
                text: Tr.tr("Media"),
                enabled: Config.dashboard.showMedia
            },
            {
                key: "performance",
                component: performanceComponent,
                iconName: "speed",
                text: Tr.tr("Performance"),
                enabled: Config.dashboard.showPerformance
            },
            {
                key: "prayer",
                component: prayerComponent,
                iconName: "mosque",
                text: Tr.tr("Prayer"),
                enabled: PrayerTimes.enabled
            },
        ];
        return allTabs.filter(tab => tab.enabled);
    }

    function tabIndex(key: string): int {
        for (let i = 0; i < dashboardTabs.length; i++) {
            if (dashboardTabs[i].key === key)
                return i;
        }
        return -1;
    }

    Connections {
        target: root.screenState
        function onDashboardRequestedTabChanged(): void {
            const key = root.screenState.dashboardRequestedTab;
            if (!key)
                return;
            root.screenState.dashboardRequestedTab = "";
            const idx = root.tabIndex(key);
            if (idx < 0)
                return;
            const currentKey = root.dashboardTabs[root.screenState.dashboardTab]?.key ?? "";
            if (root.screenState.dashboard && currentKey === key) {
                root.screenState.dashboard = false;
                return;
            }
            root.screenState.dashboardTab = idx;
            root.screenState.dashboard = true;
        }
    }

    readonly property real nonAnimWidth: dashboardTabs.length > 0 ? view.implicitWidth + viewWrapper.anchors.margins * 2 : 0
    readonly property real nonAnimHeight: dashboardTabs.length > 0 ? tabs.implicitHeight + tabs.anchors.topMargin + view.implicitHeight + viewWrapper.anchors.margins * 2 : 0

    implicitWidth: nonAnimWidth
    implicitHeight: nonAnimHeight

    Tabs {
        id: tabs

        anchors.top: parent.top
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.topMargin: CUtils.clamp(anchors.margins - Config.border.thickness, 0, anchors.margins)
        anchors.margins: Tokens.padding.large

        nonAnimWidth: root.nonAnimWidth - anchors.margins * 2
        screenState: root.screenState
        tabs: root.dashboardTabs
    }

    ClipRect {
        id: viewWrapper

        anchors.top: tabs.bottom
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        anchors.margins: Tokens.padding.large

        radius: Tokens.rounding.large
        color: "transparent"

        Flickable {
            id: view

            readonly property int currentIndex: Math.min(root.screenState.dashboardTab, repeater.count - 1)
            readonly property Item currentItem: {
                CUtils.dependency(repeater.count); // Trigger update on count change
                return repeater.itemAt(currentIndex);
            }

            anchors.fill: parent

            flickableDirection: Flickable.HorizontalFlick

            implicitWidth: currentItem?.implicitWidth ?? 0
            implicitHeight: currentItem?.implicitHeight ?? 0

            contentX: currentItem?.x ?? 0
            contentWidth: row.implicitWidth
            contentHeight: row.implicitHeight

            onContentXChanged: {
                if (!moving || !currentItem)
                    return;

                const x = contentX - currentItem.x;
                if (x > currentItem.implicitWidth / 2)
                    root.screenState.dashboardTab = Math.min(root.screenState.dashboardTab + 1, tabs.count - 1);
                else if (x < -currentItem.implicitWidth / 2)
                    root.screenState.dashboardTab = Math.max(root.screenState.dashboardTab - 1, 0);
            }

            onDragEnded: {
                if (!currentItem)
                    return;

                const x = contentX - currentItem.x;
                if (x > currentItem.implicitWidth / 10)
                    root.screenState.dashboardTab = Math.min(root.screenState.dashboardTab + 1, tabs.count - 1);
                else if (x < -currentItem.implicitWidth / 10)
                    root.screenState.dashboardTab = Math.max(root.screenState.dashboardTab - 1, 0);
                else
                    contentX = Qt.binding(() => currentItem?.x ?? 0);
            }

            RowLayout {
                id: row

                Repeater {
                    id: repeater

                    model: ScriptModel {
                        values: root.dashboardTabs
                    }

                    onCountChanged: {
                        if (root.screenState.dashboardTab >= count)
                            root.screenState.dashboardTab = Math.max(0, count - 1);
                    }

                    delegate: Loader {
                        id: paneLoader

                        required property int index
                        required property var modelData

                        Layout.alignment: Qt.AlignTop

                        sourceComponent: modelData.component

                        // Keep only the current page alive; during a swipe also
                        // instantiate the immediate neighbour so it is revealed
                        // smoothly. Derived from the tab index rather than the
                        // loader's own geometry, which would feed back into
                        // implicitWidth and trigger a binding loop.
                        active: index === view.currentIndex
                            || (view.moving && Math.abs(index - view.currentIndex) === 1)
                    }
                }
            }

            Component {
                id: dashComponent

                Dash {
                    screenState: root.screenState
                    facePicker: root.facePicker
                }
            }

            Component {
                id: mediaComponent

                Media {
                    screenState: root.screenState
                }
            }

            Component {
                id: performanceComponent

                Performance {
                    monitoring: root.screenState.dashboard && root.screenState.dashboardTab === root.tabIndex("performance")
                }
            }

            Component {
                id: prayerComponent

                PrayerTab {}
            }

            Component {
                id: tasksComponent

                TaskViews.Tasks {
                    active: root.screenState.dashboard && root.screenState.dashboardTab === root.tabIndex("tasks")
                    onCloseRequested: root.screenState.dashboard = false
                }
            }

            Behavior on contentX {
                Anim {}
            }
        }
    }

    Behavior on implicitWidth {
        Anim {}
    }

    Behavior on implicitHeight {
        Anim {}
    }
}
