#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
mkdir -p build target
export PATH="$(pwd)/$(ls -d target/tools/llvm-mingw-*/bin 2>/dev/null | head -1):$PATH"
export CARGO_TARGET_X86_64_PC_WINDOWS_GNULLVM_LINKER=x86_64-w64-mingw32-clang
x86_64-w64-mingw32-windres windows/tactra.rc -o target/dialog.o
mkdir -p target/runtime
cp "$(x86_64-w64-mingw32-clang -print-file-name=libunwind.a)" target/runtime/
cargo rustc --target x86_64-pc-windows-gnullvm --release --bin Tactra -- -L native=target/runtime -C link-arg=target/dialog.o
cp target/x86_64-pc-windows-gnullvm/release/Tactra.exe build/
