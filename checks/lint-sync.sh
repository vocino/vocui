#!/usr/bin/env bash
# vocui check: .luacheckrc and .wowluarc.json hold the same boundary.
# A WoW name enters either file only after Forever verification
# (wiki/API-Verification.md, verdict in wiki/API-Ledger.md), and the
# two allowlists must stay identical so the linter and the type
# checker reject the same names. Duplicates inside either list fail
# too: luacheck tolerates them silently, so a duped line reads as a
# second verdict that was never written.
#
# Usage: bash lint-sync.sh <repo-dir>
# Exit nonzero on violation. Fast, dependency-free.
set -u

dir="${1:?usage: lint-sync.sh <repo-dir>}"
fail=0

lint_rc="$dir/.luacheckrc"
lint_json="$dir/.wowluarc.json"

if [ ! -f "$lint_rc" ]; then
  echo "missing luacheck config: $lint_rc"
  exit 1
fi
if [ ! -f "$lint_json" ]; then
  echo "missing wowlua-ls config: $lint_json"
  exit 1
fi

# Quoted names in one top-level block of the luacheckrc, comments
# stripped. Config files check out CRLF on every platform here, so
# carriage returns are stripped before matching.
block_names() { # <file> <block>
  tr -d '\r' < "$1" | awk -v open="^$2 = \\{$" '
    $0 ~ open {inblock=1; next}
    inblock && /^\}/ {inblock=0}
    inblock {print}
  ' | sed 's/--.*//' | grep -o '"[^"]*"' | tr -d '"' | sort
}

# Quoted names in one named array of the wowlua-ls config.
array_names() { # <file> <key>
  tr -d '\r' < "$1" | awk -v key="\"$2\":" '
    index($0, key) && index($0, "[") {inblock=1; next}
    inblock && /\]/ {inblock=0}
    inblock {print}
  ' | grep -o '"[^"]*"' | tr -d '"' | sort
}

check_pair() { # <lint-label> <json-label> <luacheck-names> <json-names>
  lint_label="$1"
  json_label="$2"
  dupes="$(printf '%s\n' "$3" | uniq -d)"
  if [ -n "$dupes" ]; then
    echo ".luacheckrc $lint_label lists duplicates:"
    printf '%s\n' "$dupes" | sed 's/^/  /'
    fail=1
  fi
  dupes="$(printf '%s\n' "$4" | uniq -d)"
  if [ -n "$dupes" ]; then
    echo ".wowluarc.json globals.$json_label lists duplicates:"
    printf '%s\n' "$dupes" | sed 's/^/  /'
    fail=1
  fi
  only_lint="$(comm -23 <(printf '%s\n' "$3" | sort -u) <(printf '%s\n' "$4" | sort -u))"
  if [ -n "$only_lint" ]; then
    echo "in .luacheckrc $lint_label but not .wowluarc.json globals.$json_label:"
    printf '%s\n' "$only_lint" | sed 's/^/  /'
    fail=1
  fi
  only_json="$(comm -13 <(printf '%s\n' "$3" | sort -u) <(printf '%s\n' "$4" | sort -u))"
  if [ -n "$only_json" ]; then
    echo "in .wowluarc.json globals.$json_label but not .luacheckrc $lint_label:"
    printf '%s\n' "$only_json" | sed 's/^/  /'
    fail=1
  fi
}

check_pair "read_globals" "read" "$(block_names "$lint_rc" "read_globals")" "$(array_names "$lint_json" "read")"
check_pair "globals" "write" "$(block_names "$lint_rc" "globals")" "$(array_names "$lint_json" "write")"

if [ "$fail" -eq 1 ]; then
  echo "FAIL: lint allowlists disagree."
  exit 1
fi
echo "OK: lint allowlists agree."
