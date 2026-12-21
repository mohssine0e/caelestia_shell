import QtQuick
import Caelestia.Config
import Caelestia.Scheme
import qs.components

StyledRect {
    property bool first
    property bool last

    color: Colours.tPalette.surfaceContainer
    border.width: 1
    border.color: Qt.alpha(Colours.palette.outlineVariant, 0.7)
    topLeftRadius: first ? Tokens.rounding.extraLarge : Tokens.rounding.extraSmall
    topRightRadius: first ? Tokens.rounding.extraLarge : Tokens.rounding.extraSmall
    bottomLeftRadius: last ? Tokens.rounding.extraLarge : Tokens.rounding.extraSmall
    bottomRightRadius: last ? Tokens.rounding.extraLarge : Tokens.rounding.extraSmall
}
