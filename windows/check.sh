#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
export PATH="$PWD/target/tools/net:$PATH"
mkdir -p target/windows-check
rustc --edition 2021 --crate-type cdylib -O src/lib.rs -o target/windows-check/libtactra_core.dylib
dotnet build tests/windows/WindowsCheck.csproj -c Release -o target/windows-check
dotnet target/windows-check/WindowsCheck.dll
