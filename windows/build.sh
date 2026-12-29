#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
mkdir -p build target/runtime
for tools in target/tools/llvm-mingw-*/bin target/tools/net; do
    if [ -d "$tools" ]; then export PATH="$PWD/$tools:$PATH"; fi
done
linker=x86_64-w64-mingw32-clang
cp "$("$linker" -print-file-name=libunwind.a)" target/runtime/
rustc --edition 2021 --target x86_64-pc-windows-gnullvm --crate-type cdylib -O \
    -C linker="$linker" -L native=target/runtime src/lib.rs -o target/runtime/tactra_core.dll
dotnet publish windows/Tactra.csproj -c Release -o "$PWD/build"
