#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
UNIVERSAL=1 ./build.sh
codesign --verify --deep --strict build/Tactra.app
archs=$(lipo -archs build/Tactra.app/Contents/MacOS/Tactra)
[[ $archs == *arm64* && $archs == *x86_64* ]]
stage=$(mktemp -d)
trap 'rm -rf "$stage"' EXIT
ditto build/Tactra.app "$stage/Tactra.app"
ln -s /Applications "$stage/Applications"
ditto -c -k --keepParent "$stage/Tactra.app" build/Tactra-macOS.zip
hdiutil create -ov -format UDZO -fs HFS+ -volname "Tactra" -srcfolder "$stage" build/Tactra.dmg
hdiutil verify build/Tactra.dmg
