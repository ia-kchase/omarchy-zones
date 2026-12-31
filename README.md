# Zones

FancyZones-style window zones for Hyprland on large 4K screens, with an Omarchy shell bar widget to pick the layout.

On a big screen (a 4K TV or a large monitor at scale 1), windows fill the zones of the chosen layout in order and empty zones stay empty, so a single window doesn't go full screen.  Each workspace keeps its own layout.  Laptop panels and smaller or scaled-up screens keep Hyprland's normal dwindle layout, unless you pick a zone layout for a workspace there.

## Requirements

- Hyprland with a Lua config (`~/.config/hypr/hyprland.lua`).  Tested on 0.57.2.  The `hyprland.conf` format is not supported.
- The Omarchy shell (Omarchy 4.x) for the bar widget.  Without it the layout still works, and you choose layouts with `hyprctl eval`.

## Install

```
omarchy plugin add https://github.com/ia-kchase/omarchy-zones
~/.config/omarchy/plugins/kchase.zones/install.sh
```

Or clone it anywhere and run `./install.sh` from the clone, which links the widget into `~/.config/omarchy/plugins/kchase.zones`.

The installer:

- copies `hypr/zones.lua` to `~/.config/hypr/zones.lua`, saving a changed copy as `zones.lua.bak`
- copies `hypr/zones.conf` to `~/.config/hypr/zones.conf`, unless you already have one
- adds a line to the end of `hyprland.lua` to load `zones.lua`
- enables the widget on the bar and reloads Hyprland

Run it again after `git pull` to update.  `./install.sh --remove` undoes it, keeping `zones.conf` and your saved choices.

## Use

- **Bar widget:** click the grid icon to open a panel with a preview of every layout.  Each zone is numbered in the order windows fill it.  Click a preview, press its number, or use the arrows and Enter.  The choice applies to the workspace shown on that bar's screen.  **0 Auto split** (or `0` / `a`) gives the workspace Hyprland's normal tiling instead of zones, on any screen.  Right-click the icon, or press `e` in the panel, to edit `zones.conf`.  `Esc` closes the panel.
- **Super + Shift + arrows:** move the focused window into the next zone in that direction, empty or not.  A window already there swaps places with it.  On other layouts these keys swap windows as usual.
- **Command line:**
  ```
  hyprctl eval 'zones_select("quad-rows")'             # focused workspace
  hyprctl eval 'zones_select("quad-rows", 23)'         # workspace 23
  hyprctl eval 'zones_select("auto", 23)'              # workspace 23 back to normal tiling
  hyprctl eval 'zones_select("quad-rows", "default")'  # workspaces with no choice of their own
  ```

Once a workspace has more windows than its layout has zones, it switches to an even grid.  A one-zone layout (No split) stacks every window full size, with the focused one on top.

## Layouts

`~/.config/hypr/zones.conf` has one layout per line: `id | name | zones`.  Each zone is `x,y,w,h` as fractions of the screen, separated by spaces, listed in fill order:

```
quad-columns | Quadrants, down then across | 0,0,.5,.5 0,.5,.5,.5 .5,0,.5,.5 .5,.5,.5,.5
```

The default file ships with No split, two half splits, two quadrant orders, three columns, a wide centre, main + stack and six zones.  The default layout is `quad-columns`.

## Which screens

A screen gets zones when its mode is at least 3840x2160 and its logical width (pixels / scale) is at least 3000.  `eDP` laptop panels never do.  Change `MIN_LOGICAL_WIDTH` at the top of `zones.lua` to adjust.  Plugging in or removing a screen re-checks automatically.

## State

Saved in `~/.local/state/hypr/` (or `$XDG_STATE_HOME/hypr/`):

- `zones-workspaces`: one `WORKSPACE LAYOUT` per line
- `zones-active`: the default layout
- `zones-monitors`: the screens that currently get zones, read by the widget

## License

MIT
