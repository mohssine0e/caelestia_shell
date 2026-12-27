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

    Rect {
        Layout.row: 0
        Layout.column: 1
        Layout.preferredWidth: 360
        Layout.preferredHeight: 132

        radius: Tokens.rounding.extraLarge

        TasksCard {
            screenState: root.screenState
        }
    }

    Rect {
        Layout.row: 1
        Layout.column: 0
        Layout.columnSpan: 2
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
