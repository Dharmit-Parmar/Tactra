#!/bin/sh
set -eu
cd "$(dirname "$0")"
cargo test --lib
cargo build --release --lib
swiftc -O -assert-config Debug -import-objc-header mac/Bridge.h mac/Gesture.swift mac/Check.swift target/release/libtactra.a -o target/check
target/check
swiftc -import-objc-header mac/Bridge.h mac/Gesture.swift mac/Pad.swift mac/Store.swift mac/Feedback.swift mac/Updates.swift mac/SequenceCheck.swift target/release/libtactra.a -o target/sequence-check
target/sequence-check
