#!/usr/bin/env bash
# Installs Zones for the current user: the bar widget (a link to this folder),
# the layout (zones.lua), the layouts file (zones.conf, kept if it exists) and
# a line in hyprland.lua that loads the layout. Safe to run again.
#   ./install.sh            install or update
#   ./install.sh --remove   undo (keeps zones.conf and the saved choices)
set -euo pipefail

repo=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)
config=${XDG_CONFIG_HOME:-$HOME/.config}
hypr=$config/hypr
plugin=$config/omarchy/plugins/kchase.zones
main=$hypr/hyprland.lua
marker="-- Zones (omarchy-zones)"
loader='dofile((os.getenv("XDG_CONFIG_HOME") or (os.getenv("HOME") .. "/.config")) .. "/hypr/zones.lua")'

reload() { command -v hyprctl >/dev/null && [ -n "${HYPRLAND_INSTANCE_SIGNATURE:-}" ] && hyprctl reload >/dev/null || true; }

if [ "${1:-}" = "--remove" ]; then
  command -v omarchy >/dev/null && omarchy plugin disable kchase.zones >/dev/null 2>&1 || true
  [ -L "$plugin" ] && rm "$plugin"
  if [ -f "$main" ]; then
    sed -i "/^$marker\$/,+1d" "$main"
  fi
  rm -f "$hypr/zones.lua"
  reload
  echo "Zones removed; $hypr/zones.conf left in place."
  exit 0
fi

[ -f "$main" ] || { echo "No $main: Zones needs Hyprland's Lua config (hyprland.lua)." >&2; exit 1; }
mkdir -p "$hypr" "$(dirname "$plugin")"

# Bar widget: this folder, unless it is already the plugin folder.
if [ "$(readlink -f "$plugin" 2>/dev/null)" != "$repo" ]; then
  if [ -e "$plugin" ] || [ -L "$plugin" ]; then
    echo "$plugin exists and is not this folder; remove it first." >&2; exit 1
  fi
  ln -s "$repo" "$plugin"
fi

# Layout engine, and the layouts file unless you already have one.
if [ -f "$hypr/zones.lua" ] && ! cmp -s "$repo/hypr/zones.lua" "$hypr/zones.lua"; then
  cp "$hypr/zones.lua" "$hypr/zones.lua.bak"
  echo "Saved the old zones.lua as zones.lua.bak."
fi
install -m 644 "$repo/hypr/zones.lua" "$hypr/zones.lua"
[ -f "$hypr/zones.conf" ] || install -m 644 "$repo/hypr/zones.conf" "$hypr/zones.conf"

# Load it last, after your bindings (it takes over Super + Shift + arrows).
if ! grep -qE 'hypr[./]zones|zones\.lua' "$main"; then
  printf '\n%s\n%s\n' "$marker" "$loader" >> "$main"
fi

if command -v omarchy >/dev/null; then
  omarchy plugin enable kchase.zones >/dev/null 2>&1 || omarchy bar put kchase.zones >/dev/null 2>&1 || true
fi
reload
echo "Zones installed. Click the grid icon in the bar to pick a layout."
