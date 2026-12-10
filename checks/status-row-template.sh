#!/usr/bin/env bash
# VocUI check: the root status rows paint (Craft, "Settings panels").
# core/StatusRow.xml must define VocUIStatusRowTemplate inheriting
# Blizzard's SettingsListElementTemplate with the parent mixin named
# explicitly and the control-row size: the bare template carries no
# <Size> (zero-extent frames never paint), and the top mixin is not
# inherited (without it rows hover with no text). core/Settings.lua
# must build through the sized template, never the bare one.
#
# Usage: bash status-row-template.sh <repo-dir>
# Exit nonzero on violation.

set -u
dir="${1:?usage: status-row-template.sh <repo-dir>}"
f="$dir/core/StatusRow.xml"
lua="$dir/core/Settings.lua"
fail=0

if [ ! -f "$f" ]; then
  echo "FAIL: $f is missing (the root status rows need VocUIStatusRowTemplate)."
  exit 1
fi
if ! grep -q 'name="VocUIStatusRowTemplate"' "$f"; then
  echo "FAIL: $f names no VocUIStatusRowTemplate."
  fail=1
fi
if ! grep -q 'inherits="SettingsListElementTemplate"' "$f"; then
  echo "FAIL: $f does not inherit SettingsListElementTemplate."
  fail=1
fi
if ! grep -q 'mixin="SettingsListElementMixin"' "$f"; then
  echo "FAIL: $f names no SettingsListElementMixin (rows hover with no text)."
  fail=1
fi
if ! grep -q '<Size x="280" y="26"/>' "$f"; then
  echo "FAIL: $f carries no 280 by 26 <Size> (zero-extent rows never paint)."
  fail=1
fi
if ! grep -q '<OnLoad method="OnLoad"/>' "$f"; then
  echo "FAIL: $f wires no OnLoad (cbrHandles never built, Init fails, rows hover with no text)."
  fail=1
fi
if ! grep -q 'CreateElementInitializer("VocUIStatusRowTemplate"' "$lua"; then
  echo "FAIL: core/Settings.lua builds through no VocUIStatusRowTemplate."
  fail=1
fi
if grep -q 'CreateElementInitializer("SettingsListElementTemplate"' "$lua"; then
  echo "FAIL: core/Settings.lua builds through the bare template (no <Size>, never paints)."
  fail=1
fi

if [ "$fail" = 1 ]; then
  exit 1
fi
echo "OK: status rows inherit the native row with its mixin and a real size."
