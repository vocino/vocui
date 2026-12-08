#!/usr/bin/env bash
# VocUI check: two type levels, no custom fonts (Craft, "Two type
# levels"). Fails on font files or font definitions in Lua: the whole
# package renders in the client's own fonts. GameFont* template names
# are stock chrome, not custom fonts, and stay.
#
# Usage: bash no-custom-fonts.sh <repo-dir>
# Exit nonzero on violation. Comments are stripped before matching.

set -u
dir="${1:?usage: no-custom-fonts.sh <repo-dir>}"
fail=0
pattern='\.(ttf|otf)([^a-zA-Z]|$)|CreateFont\(|SetFont\('

while IFS= read -r f; do
  hits="$(sed -E 's/--.*$//' "$f" | grep -nE "$pattern" || true)"
  if [ -n "$hits" ]; then
    echo "custom font in $f:"
    echo "$hits" | head -5
    fail=1
  fi
done < <(find "$dir" -name '*.lua' -not -path '*/.git/*' -not -path '*/tests/*' -not -path '*/.reference/*' -not -path '*/.release/*')

if [ "$fail" -eq 1 ]; then
  echo "FAIL: no font files and no font definitions; the client owns the type scale (Craft \"Two type levels\")."
  exit 1
fi
echo "OK: no custom fonts."
