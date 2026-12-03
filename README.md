# Column Control

A Quickshell plugin for Omarchy that combines a bar widget for selecting the focused window's width in Hyprland's scrolling layout with configurable screen hot corners.

The compact card offers width presets, full-width, fullscreen, center, and close-focused-window actions. The Apps and To Know buttons in the right hot-corner menu open Column Control's app grid and knowledge card. The app grid searches and launches installed apps. To Know includes calculator, dictionary, unit conversion, weather, and color lookup; `Super+D` toggles it. Its last expression is saved to `~/.config/omarchy/qnowledge.json`, and it opens on the monitor under the pointer. QNote opens a multi-note editor with per-note colors and text controls; notes are saved to `~/.config/omarchy/column-control-notes.json`. Blank note titles follow the first three words of their content and fall back to a generated note name. `Super+N` toggles QNote, which opens on the monitor under the pointer. The width glyphs use the supplied compact PNGs, while the expanded preset cards use the framed variants and the bar button uses `column_white.png`. Expand the card to customize the three preset percentages. Values are stored in `~/.config/omarchy/column-width.json`.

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

Copy this directory to `~/.config/omarchy/plugins/zm.column-control`, add `zm.column-control` to `plugins` and its bar widget to the bar layout in `~/.config/omarchy/shell.json`. Bind a key with `{ panel = "zm.column-control" }` if desired.
