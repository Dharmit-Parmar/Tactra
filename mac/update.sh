#!/bin/bash
set -eu
export PATH=/usr/bin:/bin:/usr/sbin:/sbin
app=$1
id=$2
package=$3
hash=$4
fail() { echo "$1"; exit 1; }
[[ $id =~ ^[a-f0-9]{40}$ && $hash =~ ^[a-f0-9]{64}$ && $package == "Tactra-macOS.zip" ]] || fail "Invalid release."
[[ $app == /*.app && $app != /Volumes/* && $app != */AppTranslocation/* ]] || fail "Drag Tactra to Applications and reopen it first."
tmp=$(mktemp -d "$(dirname "$app")/.tactra.XXXXXXXX") || fail "Install Tactra in a writable Applications folder."
trap 'rm -rf "$tmp"' EXIT
archive=$5
size=$6
[[ $archive == /*.zip && $size =~ ^[0-9]+$ ]] || fail "Invalid download destination."
valid() { [[ -f "$archive" && $(shasum -a 256 "$archive" | cut -d' ' -f1) == "$hash" ]]; }
if ! valid; then
  if [[ -f "$archive" && $(stat -f %z "$archive") -ge $size ]]; then rm "$archive"; fi
  curl --proto '=https' --proto-redir '=https' -fsSL --connect-timeout 8 --speed-limit 1 --speed-time 15 --retry 2 -C - --max-time 180 "https://github.com/Dharmit-Parmar/Tactra/releases/download/build-$id/$package" -o "$archive" || fail "Download paused. Try again to resume."
  valid || { rm "$archive"; fail "Release checksum mismatch."; }
fi
ditto -x -k "$archive" "$tmp" || fail "Couldn’t extract Tactra."
new="$tmp/Tactra.app"
plist="$new/Contents/Info.plist"
[[ $(plutil -extract CFBundleIdentifier raw "$plist") == dev.tactra.desktop && $(plutil -extract TactraCommit raw "$plist") == "$id" ]] || fail "Wrong application or revision."
codesign --verify --deep --strict "$new" || fail "Application signature check failed."
mv "$app" "$tmp/previous.app" || fail "Cannot replace Tactra in this location."
if ! mv "$new" "$app"; then
  mv "$tmp/previous.app" "$app" || { trap - EXIT; fail "Recover the previous copy from $tmp"; }
  fail "Couldn’t replace Tactra."
fi
if ! open -n "$app" >/dev/null 2>&1; then
  mv "$app" "$tmp/failed.app" && mv "$tmp/previous.app" "$app" || { trap - EXIT; fail "Recover the previous copy from $tmp"; }
  fail "Couldn’t start the update. Restored the previous version."
fi
