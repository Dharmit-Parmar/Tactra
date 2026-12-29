$ErrorActionPreference = 'Stop'
Set-Location (Join-Path $PSScriptRoot '..')
New-Item -ItemType Directory -Force target/runtime | Out-Null
rustc --edition 2021 --target x86_64-pc-windows-msvc --crate-type cdylib -O src/lib.rs -o target/runtime/tactra_core.dll
if ($LASTEXITCODE) {throw 'Rust compilation failed'}
dotnet publish windows/Tactra.csproj -c Release -o build --self-contained true
if ($LASTEXITCODE) {throw 'Desktop build failed'}
