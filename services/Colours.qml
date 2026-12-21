pragma Singleton

import QtQuick
import Caelestia.Config
import Caelestia.Scheme as Scheme

// Compatibility wrapper around the C++ scheme module (Caelestia.Scheme).
// Keeps the shell's existing Colours API (palette aliases, custom task helpers,
// and transparency convenience object) working while exposing the upstream
// Scheme.Colours properties and helpers.
QtObject {
    id: root

    enum Mode {
        Light,
        Dark
    }

    readonly property var palette: Scheme.Colours.palette
    readonly property var tPalette: Scheme.Colours.tPalette
    readonly property string scheme: Scheme.Colours.scheme
    readonly property string flavour: Scheme.Colours.flavour
    readonly property int mode: Scheme.Colours.mode
    readonly property bool light: Scheme.Colours.mode === Scheme.Colours.Light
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

    function _layer(c: color, l: int): color {
        return Scheme.Colours._layer(c, l);
    }

    function oklch(l: real, c: real, h: real): color {
        return Scheme.Colours.oklch(l, c, h);
    }

    function toOklch(c: color): vector3d {
        return Scheme.Colours.toOklch(c);
    }

    function maxChroma(l: real, h: real): real {
        return Scheme.Colours.maxChroma(l, h);
    }

    function setMode(m: var, commit): void {
        if (commit === undefined)
            Scheme.Colours.setMode(m);
        else
            Scheme.Colours.setMode(m, commit);
    }

    function setScheme(name: string, flavour: string, commit): void {
        if (commit === undefined)
            Scheme.Colours.setScheme(name, flavour);
        else
            Scheme.Colours.setScheme(name, flavour, commit);
    }

    function setFlavour(flavour: string, commit): void {
        if (commit === undefined)
            Scheme.Colours.setFlavour(flavour);
        else
            Scheme.Colours.setFlavour(flavour, commit);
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
