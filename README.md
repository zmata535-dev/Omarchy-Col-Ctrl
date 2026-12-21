# Column Control

A Quickshell plugin for Omarchy that combines a bar widget for selecting the focused window's width in Hyprland's scrolling layout with configurable screen hot corners.

The compact card offers width presets, full-width, fullscreen, center, and close-focused-window actions. Its expanded card configures hot-corner size, delay, and actions. The width glyphs use the supplied compact PNGs, while the expanded preset cards use the framed variants and the bar button uses `column_white.png`. Expand the card to customize the three preset percentages. Values are stored in `~/.config/omarchy/column-width.json`.

The top-right menu, app grid, QNote, To Know, and right-edge visibility controls are provided by the separate Omarchy-QMenu plugin.

Hot corners work on every monitor. By default, the top-left corner toggles the Column Control popup, the top-right opens its action menu, and the lower corners focus left or right. In the expanded card, adjust trigger size and delay, then click a corner's action to cycle through the available actions. These settings are saved to `~/.config/omarchy/hot-corners.json`. You can still configure argument-list commands there:

```json
{
  "size": 6,
  "delayMs": 120,
  "corners": {
    "top-left": { "action": "open-column-control" },
    "top-right": { "action": "command", "command": ["omarchy", "capture", "screenshot"] }
  }
}
```

Corner names are `top-left`, `top-right`, `bottom-left`, and `bottom-right`. Preset actions are `open-column-control`, `show-desktop`, `focus-left`, `focus-right`, `center-focused`, and `close-focused`; `command` with a non-empty argument array is also supported. Unlisted corners are disabled. The default corner configuration opens Column Control from the top-left, centers the focused column from the top-right, and focuses left or right from the lower corners.

## Install

Copy this directory to `~/.config/omarchy/plugins/io.github.zmata535-dev.column-control`, add `io.github.zmata535-dev.column-control` to `plugins` and its bar widget to the bar layout in `~/.config/omarchy/shell.json`. Bind a key with `{ panel = "io.github.zmata535-dev.column-control" }` if desired.
