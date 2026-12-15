# Color system

The active palette is **dynamic**: Caelestia CLI generates it from the current
wallpaper and writes it to `~/.local/state/caelestia/scheme.json` (120 colour
roles). `Colours.palette` exposes the same Material 3 roles to every QML
layout. The defaults in [`services/Colours.qml`](services/Colours.qml) are only
a startup fallback used before the state file loads.

The static **Dark Green / Hard Dark** palette in
[`themes/darkgreen-hard-dark.txt`](themes/darkgreen-hard-dark.txt) is kept as a
theme that can be selected explicitly; it is not what the shell currently
loads.

## Rules for layouts

These hold regardless of which palette is active, because they reference roles
rather than hex values:

- Use `m3surface` and the container roles for layout layers.
- Use the matching `on*` role for text and icons on filled controls.
- Use `m3primary` for focus, selection, and the active lyric;
  `m3onSurfaceVariant` for quiet text.
- Use `m3tertiary` for favourites and `m3error` for urgent status. Do not
  encode meaning by hue alone; the palette changes with the wallpaper.
- Keep hex values in the theme files and the `Colours.qml` startup defaults,
  never in individual QML views. Alpha may be applied to a role.
- Use `Colours.streakColour()` and `Colours.favouriteColour` for the
  task-specific roles rather than picking a palette colour at the call site.

## Contrast

Do not hard-code contrast figures here: they depend on the generated palette
and change with every wallpaper. When adding text on a coloured surface, check
the actual pair with a contrast checker against the current `scheme.json`
values (aim for 4.5:1 for normal text). Opacity, wallpaper images, and
translucent overlays lower the effective ratio; check those against their real
background.

## Verifying the active palette

```bash
python3 -c "import json,os; d=json.load(open(os.path.expanduser('~/.local/state/caelestia/scheme.json'))); print(d['name'], d['flavour']); print(d['colours']['primary'])"
```

Material 3 role guidance: <https://m3.material.io/m3/pages/color-roles>.
