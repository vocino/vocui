#!/usr/bin/env bash
# VocUI check: option labels are actions, never shouting (Craft, "Labels
# are actions"). Fails on a multi-word `label = "..."` with no lowercase
# letter anywhere: "Show bars" passes, "SHOW BARS" does not. Single-word
# acronyms ("XP", "DPS") are left alone.
#
# Usage: bash no-all-caps-labels.sh <repo-dir>
# Exit nonzero on violation. Comments are stripped before matching.

set -u
dir="${1:?usage: no-all-caps-labels.sh <repo-dir>}"
fail=0

while IFS= read -r f; do
  while IFS= read -r line; do
    text="$(printf '%s' "$line" | sed -E 's/^[^"]*"//; s/"[^"]*$//')"
    case "$text" in
      *[a-z]*) ;;
      *' '*)
        echo "all-caps label in $f:"
        echo "  $line"
        fail=1
        ;;
    esac
  done < <(sed -E 's/--.*$//' "$f" | grep -nE 'label[[:space:]]*=[[:space:]]*"' || true)
done < <(find "$dir" -name '*.lua' -not -path '*/.git/*' -not -path '*/tests/*' -not -path '*/.reference/*' -not -path '*/.release/*')

if [ "$fail" -eq 1 ]; then
  echo "FAIL: write labels in sentence case; no all-caps labels (Craft \"Labels are actions\")."
  exit 1
fi
echo "OK: option labels are sentence case."
