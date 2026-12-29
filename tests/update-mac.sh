#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
dir=$(mktemp -d)
trap 'rm -rf "$dir"' EXIT
export fixture="$PWD/build/Tactra-macOS.zip"
app="$dir/Test Install.app"
mkdir "$app"
touch "$app/old"
id=$(plutil -extract TactraCommit raw build/Tactra.app/Contents/Info.plist)
hash=$(shasum -a 256 "$fixture" | cut -d' ' -f1)
# Stub only the network and relaunch in a disposable copy of the updater.
sed -e 's/^curl .* || fail /cp "$fixture" "$tmp\/app.zip" || fail /' -e 's/^if ! open -n /if ! "$launch" /' mac/update.sh > "$dir/update.sh"
export launch=/usr/bin/false
if bash "$dir/update.sh" "$app" "$id" Tactra-macOS.zip "$(printf '%064d' 0)"; then exit 1; fi
test -f "$app/old"
if bash "$dir/update.sh" "$app" "$id" Tactra-macOS.zip "$hash"; then exit 1; fi
test -f "$app/old"
export launch=/usr/bin/true
bash "$dir/update.sh" "$app" "$id" Tactra-macOS.zip "$hash"
codesign --verify --deep --strict "$app"
test ! -f "$app/old"
echo 'Checksum rejection, rollback and installation passed'
