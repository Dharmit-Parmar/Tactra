#!/bin/sh
set -eu
cd "$(dirname "$0")"
cargo build --release --lib
app=build/Tactra.app/Contents
mkdir -p "$app/MacOS"
cp mac/Info.plist "$app/"
mkdir -p "$app/Resources"
revision=${TACTRA_COMMIT:-$(git rev-parse HEAD 2>/dev/null || echo unknown)}
plutil -insert TactraCommit -string "$revision" "$app/Info.plist"
cp mac/update.sh "$app/Resources/"
cp mac/Tactra.icns "$app/Resources/"
cp docs/icon.png "$app/Resources/TactraPreview.png"
compile() {
  swiftc -target "$1-apple-macosx14.0" -O -whole-module-optimization -import-objc-header mac/Bridge.h mac/Gesture.swift mac/Pad.swift mac/Levels.swift mac/Feedback.swift mac/Store.swift mac/Updates.swift mac/Tactra.swift "$2" -o "$3"
}
compile "$(uname -m)" target/release/libtactra.a "$app/MacOS/Tactra"
if [ "${UNIVERSAL:-0}" = 1 ]; then
  other=x86_64
  if [ "$(uname -m)" = x86_64 ]; then other=arm64; fi
  triple=$other-apple-darwin
  if [ "$other" = arm64 ]; then triple=aarch64-apple-darwin; fi
  cargo build --release --lib --target "$triple"
  compile "$other" "target/$triple/release/libtactra.a" target/Tactra-other
  lipo -create "$app/MacOS/Tactra" target/Tactra-other -output "$app/MacOS/Tactra"
fi
codesign --force --sign - build/Tactra.app
