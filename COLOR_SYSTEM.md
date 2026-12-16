# Color system

The active palette is **dynamic**: Caelestia CLI generates it from the current
wallpaper and writes it to `~/.local/state/caelestia/scheme.json` (120 colour
keys: the Material 3 roles plus terminal (`term*`), Catppuccin-style names
(`base`, `crust`, `mauve`, …) and the `k*` link roles). `Colours.palette`
exposes the 58 Material 3 roles and the 16 `term*` roles; the other keys in the
file are not available through it. The defaults in
[`services/Colours.qml`](services/Colours.qml) are only a startup fallback used
before the state file loads.

`Colours.palette` is the flat, opaque palette. `Colours.tPalette` exposes the
same roles already blended for translucent surfaces by `Colours.layer()`, and is
what most cards and rows use for their fill. Reach for `tPalette` when the
surface sits on a translucent background, and `palette` for text, icons and
borders.

The **Dark Green / Hard Dark** palette is a scheme the CLI can select with
`caelestia scheme set --name darkgreen --flavour hard`; it lives in the CLI's
own scheme data, not in this repository. The copy in
[`themes/darkgreen-hard-dark.txt`](themes/darkgreen-hard-dark.txt) is a
reference only — `themes/` is not installed by `CMakeLists.txt` and nothing
reads it at runtime. It is not what the shell currently loads (`caelestia scheme
get` reports `dynamic`).

## Rules for layouts

These hold regardless of which palette is active, because they reference roles
rather than hex values. In QML the roles are reached as
`Colours.palette.m3…` or `Colours.tPalette.m3…`; there is no bare `m3…` in
scope.

- Use `m3surface` and the container roles for layout layers.
- Use the matching `on*` role for text and icons on filled controls.
- Use `m3primary` for focus, selection, and the active lyric;
  `m3onSurfaceVariant` for quiet text.
- Use `m3tertiary` for favourites and `m3error` for urgent status. Do not
  encode meaning by hue alone; the palette changes with the wallpaper.
- Keep hex values in the `Colours.qml` startup defaults, never in individual
  QML views; the only other hex data is the CLI's scheme files. Alpha may be
  applied to a role (`Qt.alpha(...)`), or handled by `tPalette`/`layer()`.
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
