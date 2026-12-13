#!/usr/bin/env bash
# VocUI check: settings tooltips teach (Craft, "Settings panels").
# The master toggle tooltip says what turning off means in the
# module's own words and never repeats the label: the builder reads
# the descriptor `off` line, every descriptor carrying a toggle
# declares one, and the old one-size generic line never returns.
# Conceal's hide-in-combat children chain to their own element row
# (`parent = def.key`), so they indent small under it instead of
# hanging off the master toggle at full size.
#
# Usage: bash settings-teach.sh <repo-dir>
# Exit nonzero on violation. Comments are stripped before matching.

set -u
dir="${1:?usage: settings-teach.sh <repo-dir>}"
fail=0
settings="$dir/core/Settings.lua"

body="$(sed -E 's/--.*$//' "$settings")"
if printf '%s\n' "$body" | grep -qE 'everything stays, the module just stops|"Turn " \.\. label'; then
  echo "generic master tooltip in $settings (repeats the label, teaches nothing)"
  fail=1
fi
if ! printf '%s\n' "$body" | grep -q 'mod\.off'; then
  echo "$settings never reads the descriptor off line"
  fail=1
fi

while IFS= read -r f; do
  if sed -E 's/--.*$//' "$f" | grep -qE 'toggle[[:space:]]*=[[:space:]]*"'; then
    if ! sed -E 's/--.*$//' "$f" | grep -qE 'off[[:space:]]*=[[:space:]]*"'; then
      echo "descriptor with a toggle but no off line: $f"
      fail=1
    fi
  fi
done < <(find "$dir/modules" -name '*.lua' -type f)

if ! sed -E 's/--.*$//' "$dir/modules/conceal/Conceal.lua" | grep -q 'parent = def.key'; then
  echo "Conceal hide-in-combat rows chain to no element parent"
  fail=1
fi

if [ "$fail" -eq 1 ]; then
  echo "FAIL: master tooltips teach the off consequence; children chain to their element (Craft \"Settings panels\")."
  exit 1
fi
echo "OK: settings tooltips teach."
