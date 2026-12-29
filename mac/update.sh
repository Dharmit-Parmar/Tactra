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
curl --proto '=https' --proto-redir '=https' -fsSL --max-time 180 "https://github.com/Dharmit-Parmar/Tactra/releases/download/build-$id/$package" -o "$tmp/app.zip" || fail "Couldn’t download Tactra."
echo "$hash  $tmp/app.zip" | shasum -a 256 -c - >/dev/null || fail "Release checksum mismatch."
ditto -x -k "$tmp/app.zip" "$tmp" || fail "Couldn’t extract Tactra."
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
