#!/bin/sh
set -eu
cd "$(dirname "$0")"
cargo build --release --lib
app=build/Tactra.app/Contents
mkdir -p "$app/MacOS"
cp mac/Info.plist "$app/"
mkdir -p "$app/Resources"
cp mac/Tactra.icns "$app/Resources/"
swiftc -target "$(uname -m)-apple-macosx14.0" -O -whole-module-optimization -import-objc-header mac/Bridge.h mac/Gesture.swift mac/Pad.swift mac/Levels.swift mac/Feedback.swift mac/Store.swift mac/Tactra.swift target/release/libtactra.a -o "$app/MacOS/Tactra"
codesign --force --sign - build/Tactra.app
