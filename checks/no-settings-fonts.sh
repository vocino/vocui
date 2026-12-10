#!/usr/bin/env bash
# VocUI check: the settings tree wears the client's type, never ours
# (Craft, "Type levels depend on the surface"). Fails if
# core/Settings.lua sets a font or a color, names a GameFont, or
# paints a |cff literal: rows, headers, tooltips, and disabled states
# all render through Blizzard's own templates
# (Blizzard_SettingControls.xml), verified on the forever branch, and
# the only SetTextColor in that implementation is the NORMAL/GRAY
# disabled switch. Comments are stripped before matching.
#
# Usage: bash no-settings-fonts.sh <repo-dir>
# Exit nonzero on violation.

set -u
dir="${1:?usage: no-settings-fonts.sh <repo-dir>}"
f="$dir/core/Settings.lua"
pattern='SetTextColor|SetFontObject|CreateFont\(|GameFont[A-Z]|\|cff[0-9a-fA-F]{6}'
hits="$(sed -E 's/--.*$//' "$f" | grep -nE "$pattern" || true)"
if [ -n "$hits" ]; then
  echo "settings chrome in $f:"
  echo "$hits" | head -5
  echo "FAIL: core/Settings.lua builds through native controls; it sets no font and no color (Craft \"Type levels\")."
  exit 1
fi
echo "OK: settings wear the client's type."
