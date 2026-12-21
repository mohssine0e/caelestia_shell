pragma Singleton

import QtQuick
import Caelestia.Config
import Caelestia.Scheme as Scheme

// Thin compatibility wrapper around the C++ scheme module (Caelestia.Scheme).
// Keeps the shell's existing Colours API (m3-prefixed palette aliases, custom
// task helpers, and transparency convenience object) working unchanged.
QtObject {
    id: root

    readonly property var palette: Scheme.Colours.palette
    readonly property var tPalette: Scheme.Colours.tPalette
    readonly property string scheme: Scheme.Colours.scheme
    readonly property string flavour: Scheme.Colours.flavour
    readonly property bool light: Scheme.Colours.mode === Scheme.ColoursImpl.Light
    readonly property bool committed: Scheme.Colours.committed
    readonly property var schemes: Scheme.Colours.schemes
    readonly property color favouriteColour: root.palette.m3tertiary
    readonly property Transparency transparency: Transparency {}

    function streakColour(streak: int): color {
        if (streak >= 20)
            return root.palette.m3error;
        if (streak >= 10)
            return root.palette.m3tertiary;
        if (streak >= 3)
            return root.palette.m3tertiaryFixedDim;
        if (streak >= 1)
            return root.palette.m3primary;
        return root.palette.m3outlineVariant;
    }

    function layer(c: color, l: int): color {
        return Scheme.Colours.layer(c, l === undefined ? 1 : l);
    }

    function setMode(mode: var): void {
        if (typeof mode === "string")
            Scheme.Colours.setMode(mode === "light" ? Scheme.ColoursImpl.Light : Scheme.ColoursImpl.Dark);
        else
            Scheme.Colours.setMode(mode);
    }

    function setScheme(name: string, flavour: string): void {
        Scheme.Colours.setScheme(name, flavour);
    }

    function setFlavour(flavour: string): void {
        Scheme.Colours.setFlavour(flavour);
    }

    function commit(): void {
        Scheme.Colours.commit();
    }

    function reset(): void {
        Scheme.Colours.reset();
    }

    component Transparency: QtObject {
        readonly property bool enabled: Tokens.transparency.enabled
        readonly property real base: Math.max(0, Math.min(1, Tokens.transparency.base))
        readonly property real layers: Math.max(0, Math.min(1, Tokens.transparency.layers))
        readonly property bool blurEnabled: Tokens.transparency.blurEnabled !== false
    }
}
