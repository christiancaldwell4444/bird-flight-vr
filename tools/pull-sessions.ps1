# Collects play-session logs (SessionRecorder) into sessions\ in the project:
#   PC:    %APPDATA%\Godot\app_userdata\Bird Flight (grey-box)\sessions
#   Quest: the app's private files over USB (debug builds, when USB debugging is allowed)
# sessions\ is gitignored: these are the player's motion data and are never committed.
param([switch]$Scan)
$ErrorActionPreference = "Continue"
$root = Split-Path -Parent $PSScriptRoot
$dest = Join-Path $root "sessions"
New-Item -ItemType Directory -Force $dest | Out-Null
if (-not (Test-Path "$dest\.gdignore")) { New-Item -ItemType File "$dest\.gdignore" | Out-Null }

$pc = Join-Path $env:APPDATA "Godot\app_userdata\Bird Flight (grey-box)\sessions"
if (Test-Path $pc) {
  New-Item -ItemType Directory -Force "$dest\pc" | Out-Null
  Copy-Item "$pc\*.csv" "$dest\pc\" -Force -ErrorAction SilentlyContinue
  Write-Host ("PC: {0} session file(s)" -f (Get-ChildItem "$dest\pc" -Filter *.csv).Count)
} else { Write-Host "PC: no sessions yet" }

$adb = Join-Path $env:LOCALAPPDATA "Android\Sdk\platform-tools\adb.exe"
if (-not (Test-Path $adb)) { $adb = "C:\Users\User\Android\Sdk\platform-tools\adb.exe" }
if (Test-Path $adb) {
  Start-Process -FilePath $adb -ArgumentList 'start-server' -WindowStyle Hidden
  Start-Sleep -Seconds 3
  $state = (& $adb get-state 2>$null)
  if ($state -eq "device") {
    New-Item -ItemType Directory -Force "$dest\quest" | Out-Null
    $tar = Join-Path $dest "quest.tar"
    cmd /c "`"$adb`" exec-out run-as org.birdflight.greybox tar -cf - files/sessions > `"$tar`""
    if ((Test-Path $tar) -and (Get-Item $tar).Length -gt 0) {
      tar -xf $tar -C "$dest\quest"
      Remove-Item $tar
      Get-ChildItem "$dest\quest\files\sessions" -Filter *.csv -ErrorAction SilentlyContinue | Move-Item -Destination "$dest\quest" -Force
      Remove-Item "$dest\quest\files" -Recurse -Force -ErrorAction SilentlyContinue
    }
    Write-Host ("Quest: {0} session file(s)" -f (Get-ChildItem "$dest\quest" -Filter *.csv -ErrorAction SilentlyContinue).Count)
  } else { Write-Host "Quest: not connected or USB debugging not allowed; skipped" }
}
if ($Scan) { & "$PSScriptRoot\session-scan.ps1" }
