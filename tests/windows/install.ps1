# Run on a clean Windows runner with no existing Tactra profile.
$ErrorActionPreference = 'Stop'
$profileDir = Join-Path $env:LOCALAPPDATA 'Tactra'
$exe = Join-Path $env:LOCALAPPDATA 'Programs/Tactra/Tactra.exe'
if ((Test-Path $profileDir) -or (Test-Path $exe)) { throw 'Requires a clean Windows runner' }
New-Item -ItemType Directory $profileDir | Out-Null
'{"SetupSeen":true}' | Set-Content (Join-Path $profileDir 'settings.json')
function Install-Tactra {
    $setup = Start-Process build/Tactra-Setup-x64.exe -ArgumentList '/S' -PassThru
    if (!$setup.WaitForExit(60000) -or $setup.ExitCode -ne 0) { throw 'Setup failed' }
    if ((Get-FileHash $exe).Hash -ne (Get-FileHash build/Tactra.exe).Hash) { throw 'Installer payload mismatch' }
}
function Wait-TactraWindow($process, $visible) {
    for ($i=0; $i -lt 100; $i++) {
        $process.Refresh()
        if ($process.HasExited) { throw 'Tactra exited unexpectedly' }
        if ($visible -and $process.MainWindowTitle -eq 'Tactra') { return }
        if (!$visible -and $process.MainWindowHandle -eq 0) { return }
        Start-Sleep -Milliseconds 200
    }
    throw "Unexpected window state. Expected visible = $visible"
}
Install-Tactra
$app = Start-Process $exe -PassThru
Wait-TactraWindow $app $true
if (!$app.CloseMainWindow()) { throw 'Could not hide editor' }
Wait-TactraWindow $app $false
$second = Start-Process $exe -PassThru
if (!$second.WaitForExit(20000)) { throw 'Duplicate process remained' }
Wait-TactraWindow $app $true
$quit = [Threading.EventWaitHandle]::OpenExisting('Local\Tactra.Install')
$quit.Set() | Out-Null
$quit.Dispose()
if (!$app.WaitForExit(10000)) { throw 'Could not quit for update' }
Install-Tactra

# The packaged artifact is already built. Compile the progress test in an isolated copy.
Copy-Item windows windows-test -Recurse
Copy-Item tests/windows/UpdateSmoke.cs windows-test
$source = 'windows-test/App.xaml.cs'
(Get-Content $source -Raw).Replace('StartChecks();', 'CheckTransfers(); return;') | Set-Content $source
dotnet build windows-test/Tactra.csproj -c Release -o target/transfer-test
if ($LASTEXITCODE) { throw 'Progress test build failed' }
$test = Start-Process target/transfer-test/Tactra.exe -PassThru
if (!$test.WaitForExit(45000) -or $test.ExitCode -ne 0) {
    if (Test-Path transfer-error.txt) { Get-Content transfer-error.txt }
    throw 'Windows update or rollback progress failed'
}
