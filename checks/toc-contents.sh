#!/usr/bin/env bash
# vocui check: VocUI.toc lists every loadable file, once, in contract order.
# A forgotten toc line is dead code with green CI: the file lints and
# tests green but never loads in the client. This check holds the
# AGENTS.md order: the core block first, then modules alphabetically by
# folder, the descriptor first within each folder.
#
# Usage: bash toc-contents.sh <repo-dir>
# Exit nonzero on violation. Fast, dependency-free.
set -u

dir="${1:?usage: toc-contents.sh <repo-dir>}"
fail=0
toc="$dir/VocUI.toc"

if [ ! -f "$toc" ]; then
  echo "missing toc: $toc"
  exit 1
fi

# Toc entries: non-empty lines that are not metadata comments. The
# toc is CRLF (like every game-side file), so carriage returns are
# stripped before any comparison.
entries="$(grep -vE '^[[:space:]]*(#|$)' "$toc" | tr -d '\r')"

# Every loadable file on disk is listed exactly once ...
while IFS= read -r f; do
  rel="${f#"$dir"/}"
  count="$(printf '%s\n' "$entries" | grep -cxF "$rel" || true)"
  if [ "$count" -eq 0 ]; then
    echo "$rel: loadable file missing from VocUI.toc (dead code: never loads in the client)"
    fail=1
  elif [ "$count" -gt 1 ]; then
    echo "$rel: listed $count times in VocUI.toc (loads twice)"
    fail=1
  fi
done < <(cd "$dir" && find core modules -type f \( -name '*.lua' -o -name '*.xml' \) | sort)

# ... and every listed core/modules path exists.
while IFS= read -r line; do
  case "$line" in
    core/*|modules/*)
      if [ ! -f "$dir/$line" ]; then
        echo "$line: in VocUI.toc but no such file"
        fail=1
      fi
      ;;
  esac
done < <(printf '%s\n' "$entries")

# The core block loads before the modules (AGENTS.md "Code Map").
first_module="$(printf '%s\n' "$entries" | grep -n '^modules/' | head -1 | cut -d: -f1 || true)"
last_core="$(printf '%s\n' "$entries" | grep -n '^core/' | tail -1 | cut -d: -f1 || true)"
if [ -n "$first_module" ] && [ -n "$last_core" ] && [ "$last_core" -gt "$first_module" ]; then
  echo "core block must precede modules in VocUI.toc (core line $last_core after first modules line $first_module)"
  fail=1
fi

# Module folders stay alphabetical; the descriptor (Folder.lua) loads first.
folders="$(printf '%s\n' "$entries" | grep '^modules/' | cut -d/ -f2 | uniq)"
ordered="$(printf '%s\n' "$folders" | sort -u)"
if [ "$folders" != "$ordered" ]; then
  # shellcheck disable=SC2086
  echo "module folders out of order in VocUI.toc: $(printf '%s ' $folders)(alphabetical by folder)"
  fail=1
fi
while IFS= read -r folder; do
  [ -n "$folder" ] || continue
  cap="$(printf '%s' "$folder" | cut -c1 | tr '[:lower:]' '[:upper:]')$(printf '%s' "$folder" | cut -c2-)"
  first="$(printf '%s\n' "$entries" | grep "^modules/$folder/" | head -1 || true)"
  if [ "$first" != "modules/$folder/$cap.lua" ]; then
    echo "modules/$folder: descriptor $cap.lua must load first (found: ${first:-nothing})"
    fail=1
  fi
done < <(printf '%s\n' "$folders")

if [ "$fail" -eq 1 ]; then
  echo "FAIL: VocUI.toc does not match the loadable tree."
  exit 1
fi
echo "OK: toc lists every loadable file, once, in contract order."
