#!/usr/bin/env bash
# VocUI check: slash toggles sound like the checkbox they are
# (Craft, "Every interaction confirms"). The two player-facing
# slash flips (`/vui ammo on|off`, `/vui xp on|off`) play the
# checkbox pair through ns.play inside their setEnabled body; a
# silent flip fails. Internal Scan/Button setEnabled helpers need
# no line here: their callers (the native page toggle, which sounds
# itself, and the slash flips above) own the sound. The builder
# never plays in its value-changed callback either (it also fires
# on programmatic sets and would double the native click).
#
# Usage: bash slash-toggle-sounds.sh <repo-dir>
# Exit nonzero on violation. Comments are stripped before matching.

set -u
dir="${1:?usage: slash-toggle-sounds.sh <repo-dir>}"
fail=0

body_of() {
  awk -v fn="$2" '
    $0 ~ ("function " fn "\\(") { in_fn = 1 }
    in_fn { print }
    in_fn && /^end[[:space:]]*$/ { exit }
  ' "$1" | sed -E 's/--.*$//'
}

for spec in "modules/ammo/Ammo.lua ammo.setEnabled" "modules/xp/Bar.lua xp.setEnabled"; do
  set -- $spec
  body="$(body_of "$dir/$1" "$2")"
  if [ -z "$body" ]; then
    echo "no $2 in $1 (the slash toggle moved; update this check with it)"
    fail=1
  elif ! printf '%s\n' "$body" | grep -q 'ns\.play'; then
    echo "silent slash toggle: $2 in $1"
    fail=1
  fi
done

if [ "$fail" -eq 1 ]; then
  echo "FAIL: every slash toggle plays the checkbox pair (Craft \"Every interaction confirms\")."
  exit 1
fi
echo "OK: slash toggles sound."
