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
sed -e 's/^  curl .* || fail /cp "$fixture" "$archive" || fail /' -e 's/^if ! open -n /if ! "$launch" /' mac/update.sh > "$dir/update.sh"
size=$(stat -f %z "$fixture")
export launch=/usr/bin/false
if bash "$dir/update.sh" "$app" "$id" Tactra-macOS.zip "$(printf '%064d' 0)" "$dir/cache.zip" "$size"; then exit 1; fi
test -f "$app/old"
if bash "$dir/update.sh" "$app" "$id" Tactra-macOS.zip "$hash" "$dir/cache.zip" "$size"; then exit 1; fi
test -f "$app/old"
export launch=/usr/bin/true
export fixture="$dir/unavailable"
bash "$dir/update.sh" "$app" "$id" Tactra-macOS.zip "$hash" "$dir/cache.zip" "$size"
codesign --verify --deep --strict "$app"
test ! -f "$app/old"
echo 'Checksum rejection, rollback and installation passed'
