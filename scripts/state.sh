#!/usr/bin/env bash
# Prints the zone layouts and current state for the widget, in sections.
state="${XDG_STATE_HOME:-$HOME/.local/state}/hypr"
echo "@active"
cat "$state/zones-active" 2>/dev/null
echo "@monitors"
cat "$state/zones-monitors" 2>/dev/null
echo "@layouts"
cat "$HOME/.config/hypr/zones.conf" 2>/dev/null
echo "@workspaces"
cat "$state/zones-workspaces" 2>/dev/null
