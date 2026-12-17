pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import Caelestia.I18n
import qs.components
import qs.components.controls
import qs.services
import qs.utils
import "../../../utils/scripts/prayer.js" as Logic

Item {
    id: root

    signal closeRequested

    readonly property var settings: PrayerTimes.settings

    function _methodOptions() {
        return Logic.METHOD_IDS.map(id => ({ value: id, label: Tr.tr(Logic.methodLabel(id)) }));
    }
    function _madhabOptions() {
        return Logic.MADHAB_IDS.map(id => ({ value: id, label: Tr.tr(Logic.MADHAB_LABELS[id]) }));
    }
    function _highLatOptions() {
        return Logic.HIGH_LATITUDE_IDS.map(id => ({ value: id, label: Tr.tr(Logic.HIGH_LATITUDE_LABELS[id]) }));
    }
    function _timeFormatOptions() {
        return Logic.TIME_FORMAT_IDS.map(id => ({ value: id, label: Tr.tr(Logic.TIME_FORMAT_LABELS[id]) }));
    }
    function _preOptions() {
        return Logic.PRE_REMINDER_OPTIONS.map(min => ({
            value: String(min),
            label: min === 0 ? Tr.tr("Off") : Tr.tr("%1 minutes before").arg(min)
        }));
    }
    function _locationModeOptions() {
        return [
            { value: "manual", label: Tr.tr("Manual") },
            { value: "auto", label: Tr.tr("Automatic") }
        ];
    }

    function _syncLocationFields() {
        if (!latField.activeFocus)
            latField.text = settings.location.latitude !== null ? String(settings.location.latitude) : "";
        if (!lonField.activeFocus)
            lonField.text = settings.location.longitude !== null ? String(settings.location.longitude) : "";
        if (!labelField.activeFocus)
            labelField.text = settings.location.label || "";
        if (!tzField.activeFocus)
            tzField.text = settings.location.timezone || "";
    }

    Component.onCompleted: _syncLocationFields()

    Connections {
        target: PrayerTimes
        function onSettingsChanged() {
            root._syncLocationFields();
        }
    }

    StyledRect {
        anchors.fill: parent
        color: Colours.tPalette.m3surfaceContainer
        radius: Tokens.rounding.largeIncreased
        border.width: 1
        border.color: Qt.alpha(Colours.palette.m3outlineVariant, 0.7)

        ColumnLayout {
            anchors.fill: parent
            anchors.margins: Tokens.padding.largeIncreased
            spacing: Tokens.spacing.small

            RowLayout {
                Layout.fillWidth: true
                spacing: Tokens.spacing.small

                StyledText {
                    Layout.fillWidth: true
                    text: Tr.tr("Prayer settings")
                    font: Tokens.font.title.medium
                    color: Colours.palette.m3onSurface
                }

                IconButton {
                    type: IconButton.Tonal
                    icon: "close"
                    onClicked: root.closeRequested()
                }
            }

            StyledRect {
                Layout.fillWidth: true
                implicitHeight: 1
                color: Qt.alpha(Colours.palette.m3outlineVariant, 0.5)
            }

            Flickable {
                id: flick
                Layout.fillWidth: true
                Layout.fillHeight: true
                contentWidth: width
                contentHeight: content.implicitHeight
                clip: true
                boundsBehavior: Flickable.StopAtBounds

                ColumnLayout {
                    id: content
                    width: flick.width
                    spacing: Tokens.spacing.extraSmall

                    SectionTitle {
                        text: Tr.tr("Location")
                    }

                    SelectorRow {
                        label: Tr.tr("Location source")
                        options: root._locationModeOptions()
                        value: root.settings.location.mode
                        onSelected: value => {
                            PrayerTimes.setSetting("location.mode", value);
                            if (value === "auto")
                                PrayerTimes.useMyLocation();
                        }
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: Tokens.spacing.small

                        StyledTextField {
                            id: latField
                            Layout.fillWidth: true
                            placeholderText: Tr.tr("Latitude")
                            placeholderFloats: false
                            horizontalPadding: 10
                            verticalPadding: 5
                            borderWidth: 1
                            radius: Tokens.rounding.small
                            font: Tokens.font.body.small
                            onEditingFinished: PrayerTimes.setSetting("location.latitude", text === "" ? null : Number(text))
                        }

                        StyledTextField {
                            id: lonField
                            Layout.fillWidth: true
                            placeholderText: Tr.tr("Longitude")
                            placeholderFloats: false
                            horizontalPadding: 10
                            verticalPadding: 5
                            borderWidth: 1
                            radius: Tokens.rounding.small
                            font: Tokens.font.body.small
                            onEditingFinished: PrayerTimes.setSetting("location.longitude", text === "" ? null : Number(text))
                        }
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: Tokens.spacing.small

                        StyledTextField {
                            id: labelField
                            Layout.fillWidth: true
                            placeholderText: Tr.tr("City label (optional)")
                            placeholderFloats: false
                            horizontalPadding: 10
                            verticalPadding: 5
                            borderWidth: 1
                            radius: Tokens.rounding.small
                            font: Tokens.font.body.small
                            onEditingFinished: PrayerTimes.setSetting("location.label", text)
                        }

                        StyledTextField {
                            id: tzField
                            Layout.preferredWidth: 150
                            placeholderText: Tr.tr("Timezone (optional)")
                            placeholderFloats: false
                            horizontalPadding: 10
                            verticalPadding: 5
                            borderWidth: 1
                            radius: Tokens.rounding.small
                            font: Tokens.font.body.small
                            onEditingFinished: PrayerTimes.setSetting("location.timezone", text.trim())
                        }
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: Tokens.spacing.small

                        StyledText {
                            Layout.fillWidth: true
                            text: PrayerTimes.locationError.length > 0
                                ? PrayerTimes.locationError
                                : Tr.tr("Times are shown in the timezone above, or the system timezone when empty.")
                            font: Tokens.font.label.small
                            color: PrayerTimes.locationError.length > 0
                                ? Colours.palette.m3error
                                : Colours.palette.m3onSurfaceVariant
                            wrapMode: Text.Wrap
                        }

                        CircularIndicator {
                            visible: PrayerTimes.locating
                            running: visible
                            implicitSize: 18
                        }

                        IconTextButton {
                            type: IconTextButton.Tonal
                            icon: "my_location"
                            text: Tr.tr("Use my location")
                            font: Tokens.font.label.small
                            disabled: PrayerTimes.locating
                            onClicked: PrayerTimes.useMyLocation()
                        }
                    }

                    SectionTitle {
                        text: Tr.tr("Calculation")
                    }

                    SelectorRow {
                        label: Tr.tr("Method")
                        options: root._methodOptions()
                        value: root.settings.method
                        onSelected: value => PrayerTimes.setSetting("method", value)
                    }

                    SelectorRow {
                        label: Tr.tr("Madhab (Asr)")
                        options: root._madhabOptions()
                        value: root.settings.madhab
                        onSelected: value => PrayerTimes.setSetting("madhab", value)
                    }

                    SelectorRow {
                        label: Tr.tr("High-latitude rule")
                        options: root._highLatOptions()
                        value: root.settings.high_latitude_rule
                        onSelected: value => PrayerTimes.setSetting("high_latitude_rule", value)
                    }

                    StyledText {
                        Layout.topMargin: Tokens.spacing.extraSmall
                        text: Tr.tr("Minute adjustments")
                        font: Tokens.font.label.small
                        color: Colours.palette.m3onSurfaceVariant
                    }

                    GridLayout {
                        Layout.fillWidth: true
                        columns: 2
                        columnSpacing: Tokens.spacing.large
                        rowSpacing: Tokens.spacing.extraSmall

                        NumberRow {
                            label: Tr.tr("Fajr")
                            value: root.settings.adjustments.fajr
                            from: -60
                            to: 60
                            onMoved: value => PrayerTimes.setSetting("adjustments.fajr", value)
                        }
                        NumberRow {
                            label: Tr.tr("Sunrise")
                            value: root.settings.adjustments.sunrise
                            from: -60
                            to: 60
                            onMoved: value => PrayerTimes.setSetting("adjustments.sunrise", value)
                        }
                        NumberRow {
                            label: Tr.tr("Dhuhr")
                            value: root.settings.adjustments.dhuhr
                            from: -60
                            to: 60
                            onMoved: value => PrayerTimes.setSetting("adjustments.dhuhr", value)
                        }
                        NumberRow {
                            label: Tr.tr("Asr")
                            value: root.settings.adjustments.asr
                            from: -60
                            to: 60
                            onMoved: value => PrayerTimes.setSetting("adjustments.asr", value)
                        }
                        NumberRow {
                            label: Tr.tr("Maghrib")
                            value: root.settings.adjustments.maghrib
                            from: -60
                            to: 60
                            onMoved: value => PrayerTimes.setSetting("adjustments.maghrib", value)
                        }
                        NumberRow {
                            label: Tr.tr("Isha")
                            value: root.settings.adjustments.isha
                            from: -60
                            to: 60
                            onMoved: value => PrayerTimes.setSetting("adjustments.isha", value)
                        }
                    }

                    SectionTitle {
                        text: Tr.tr("Friday")
                    }

                    NumberRow {
                        label: Tr.tr("Jumu'ah offset from Dhuhr (minutes)")
                        value: root.settings.jumuah.offset_minutes
                        from: -60
                        to: 60
                        onMoved: value => PrayerTimes.setSetting("jumuah.offset_minutes", value)
                    }

                    SectionTitle {
                        text: Tr.tr("Iqamah")
                    }

                    ToggleRow {
                        text: Tr.tr("Show Iqamah times")
                        checked: root.settings.iqamah.enabled
                        onToggled: value => PrayerTimes.setSetting("iqamah.enabled", value)
                    }

                    GridLayout {
                        visible: root.settings.iqamah.enabled
                        Layout.fillWidth: true
                        columns: 2
                        columnSpacing: Tokens.spacing.large
                        rowSpacing: Tokens.spacing.extraSmall

                        NumberRow {
                            label: Tr.tr("Fajr")
                            value: root.settings.iqamah.fajr
                            from: 0
                            to: 180
                            onMoved: value => PrayerTimes.setSetting("iqamah.fajr", value)
                        }
                        NumberRow {
                            label: Tr.tr("Dhuhr")
                            value: root.settings.iqamah.dhuhr
                            from: 0
                            to: 180
                            onMoved: value => PrayerTimes.setSetting("iqamah.dhuhr", value)
                        }
                        NumberRow {
                            label: Tr.tr("Jumu'ah")
                            value: root.settings.iqamah.jumuah
                            from: 0
                            to: 180
                            onMoved: value => PrayerTimes.setSetting("iqamah.jumuah", value)
                        }
                        NumberRow {
                            label: Tr.tr("Asr")
                            value: root.settings.iqamah.asr
                            from: 0
                            to: 180
                            onMoved: value => PrayerTimes.setSetting("iqamah.asr", value)
                        }
                        NumberRow {
                            label: Tr.tr("Maghrib")
                            value: root.settings.iqamah.maghrib
                            from: 0
                            to: 180
                            onMoved: value => PrayerTimes.setSetting("iqamah.maghrib", value)
                        }
                        NumberRow {
                            label: Tr.tr("Isha")
                            value: root.settings.iqamah.isha
                            from: 0
                            to: 180
                            onMoved: value => PrayerTimes.setSetting("iqamah.isha", value)
                        }
                    }

                    SectionTitle {
                        text: Tr.tr("Display")
                    }

                    SelectorRow {
                        label: Tr.tr("Clock")
                        options: root._timeFormatOptions()
                        value: root.settings.display.time_format
                        onSelected: value => PrayerTimes.setSetting("display.time_format", value)
                    }

                    ToggleRow {
                        text: Tr.tr("Show Sunrise row")
                        checked: root.settings.display.show_sunrise
                        onToggled: value => PrayerTimes.setSetting("display.show_sunrise", value)
                    }

                    ToggleRow {
                        text: Tr.tr("Show seconds in countdown")
                        checked: root.settings.display.show_seconds
                        onToggled: value => PrayerTimes.setSetting("display.show_seconds", value)
                    }

                    ToggleRow {
                        text: Tr.tr("Show Hijri date")
                        checked: root.settings.display.show_hijri
                        onToggled: value => PrayerTimes.setSetting("display.show_hijri", value)
                    }

                    NumberRow {
                        visible: root.settings.display.show_hijri
                        label: Tr.tr("Hijri date adjustment (days)")
                        value: root.settings.display.hijri_adjust_days
                        from: -2
                        to: 2
                        onMoved: value => PrayerTimes.setSetting("display.hijri_adjust_days", value)
                    }

                    SectionTitle {
                        text: Tr.tr("Notifications")
                    }

                    ToggleRow {
                        text: Tr.tr("Prayer reminders")
                        checked: root.settings.notifications.enabled
                        onToggled: value => PrayerTimes.setSetting("notifications.enabled", value)
                    }

                    SelectorRow {
                        visible: root.settings.notifications.enabled
                        label: Tr.tr("Pre-reminder")
                        options: root._preOptions()
                        value: String(root.settings.notifications.pre_minutes)
                        onSelected: value => PrayerTimes.setSetting("notifications.pre_minutes", Number(value))
                    }

                    StyledText {
                        Layout.fillWidth: true
                        text: Tr.tr("The bell button on the main panel can mute the next prayer or all reminders without opening settings.")
                        font: Tokens.font.label.small
                        color: Colours.palette.m3onSurfaceVariant
                        wrapMode: Text.Wrap
                    }

                    SectionTitle {
                        text: Tr.tr("Tab")
                    }

                    ToggleRow {
                        text: Tr.tr("Show Prayer tab in dashboard")
                        checked: root.settings.enabled
                        onToggled: value => PrayerTimes.setSetting("enabled", value)
                    }

                    Item {
                        Layout.preferredHeight: Tokens.spacing.small
                    }
                }
            }
        }
    }

    component SectionTitle: StyledText {
        Layout.topMargin: Tokens.spacing.medium
        font: Tokens.font.label.builders.small.capitalisation(Font.AllUppercase).letterSpacing(1.0).build()
        color: Colours.palette.m3primary
    }

    component ToggleRow: RowLayout {
        id: toggleRow

        property alias text: label.text
        property bool checked
        signal toggled(bool checked)

        Layout.fillWidth: true
        spacing: Tokens.spacing.small
        implicitHeight: 30

        StyledText {
            id: label
            Layout.fillWidth: true
            font: Tokens.font.body.small
            color: Colours.palette.m3onSurface
            elide: Text.ElideRight
        }

        StyledSwitch {
            checked: toggleRow.checked
            onToggled: toggleRow.toggled(checked)
        }
    }

    component SelectorRow: RowLayout {
        id: selector

        property string label: ""
        property var options: []
        property string value: ""
        signal selected(string value)

        readonly property int currentIndex: {
            for (let i = 0; i < options.length; i++) {
                if (String(options[i].value) === String(value))
                    return i;
            }
            return 0;
        }
        readonly property string currentLabel: options.length > 0 && currentIndex >= 0
            ? options[currentIndex].label
            : ""

        Layout.fillWidth: true
        spacing: Tokens.spacing.extraSmall
        implicitHeight: 34

        StyledText {
            Layout.fillWidth: true
            text: selector.label
            font: Tokens.font.body.small
            color: Colours.palette.m3onSurface
            elide: Text.ElideRight
        }

        IconButton {
            type: IconButton.Text
            icon: "chevron_left"
            enabled: selector.options.length > 1
            onClicked: {
                const len = selector.options.length;
                if (len < 2)
                    return;
                const idx = (selector.currentIndex - 1 + len) % len;
                selector.selected(String(selector.options[idx].value));
            }
        }

        StyledText {
            Layout.preferredWidth: 210
            text: selector.currentLabel
            font: Tokens.font.body.small
            color: Colours.palette.m3primary
            horizontalAlignment: Text.AlignHCenter
            elide: Text.ElideRight
        }

        IconButton {
            type: IconButton.Text
            icon: "chevron_right"
            enabled: selector.options.length > 1
            onClicked: {
                const len = selector.options.length;
                if (len < 2)
                    return;
                const idx = (selector.currentIndex + 1) % len;
                selector.selected(String(selector.options[idx].value));
            }
        }
    }

    component NumberRow: RowLayout {
        id: numberRow

        property string label: ""
        property real value: 0
        property real from: 0
        property real to: 99
        signal moved(real value)

        Layout.fillWidth: true
        spacing: Tokens.spacing.small
        implicitHeight: 34

        StyledText {
            Layout.fillWidth: true
            text: numberRow.label
            font: Tokens.font.body.small
            color: Colours.palette.m3onSurface
            elide: Text.ElideRight
        }

        StyledSpinBox {
            from: numberRow.from
            to: numberRow.to
            stepSize: 1
            value: numberRow.value
            cLayer: 2
            onValueModified: numberRow.moved(value)
        }
    }
}
