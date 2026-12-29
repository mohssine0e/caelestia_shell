import QtQuick.Layouts
import Caelestia.Config
import Caelestia.Scheme
import qs.components
import qs.components.filedialog
import qs.modules.dashboard.dash

GridLayout {
    id: root

    required property ScreenState screenState
    required property FileDialog facePicker

    rowSpacing: Tokens.spacing.medium
    columnSpacing: Tokens.spacing.medium

    Rect {
        Layout.row: 0
        Layout.column: 0
        Layout.columnSpan: 2
        Layout.preferredWidth: Math.max(Tokens.sizes.dashboard.userWidth, 450)
        Layout.preferredHeight: 132
        Layout.fillWidth: true

        radius: Tokens.rounding.extraLarge

        User {
            id: user

            screenState: root.screenState
            facePicker: root.facePicker
        }
    }

    TimerCard {
        Layout.row: 0
        Layout.column: 2
        Layout.preferredWidth: 300
        Layout.preferredHeight: 132
    }

    Rect {
        Layout.row: 1
        Layout.column: 0
        Layout.columnSpan: 3
        Layout.fillWidth: true
        Layout.minimumWidth: 960
        Layout.preferredHeight: calendar.implicitHeight

        radius: Tokens.rounding.extraLarge

        Calendar {
            id: calendar

            screenState: root.screenState
        }
    }

    component Rect: StyledRect {
        color: Colours.tPalette.surfaceContainer
        border.width: 1
        border.color: Qt.alpha(Colours.palette.outlineVariant, 0.7)
    }
}
