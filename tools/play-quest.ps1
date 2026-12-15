# Installs the latest Quest build on the headset over USB and starts it.
# Rebuilds builds\quest\BirdFlight.apk first when it is older than the game's
# sources (src, data, addons, project.godot, export_presets.cfg) or with -Rebuild.
#   powershell -ExecutionPolicy Bypass -File tools\play-quest.ps1 [-Rebuild] [-NoLaunch]
param([switch]$Rebuild, [switch]$NoLaunch, [int]$WaitSeconds = 90)
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$apk = Join-Path $root 'builds\quest\BirdFlight.apk'
$package = 'org.birdflight.greybox'

function Stop-WithMessage([string]$msg) { Write-Host ""; Write-Host "FAILED: $msg" -ForegroundColor Red; exit 1 }

# --- adb ---
$adb = $null
foreach ($c in @("$env:ANDROID_HOME\platform-tools\adb.exe", "$env:ANDROID_SDK_ROOT\platform-tools\adb.exe", "$env:USERPROFILE\Android\Sdk\platform-tools\adb.exe", "$env:LOCALAPPDATA\Android\Sdk\platform-tools\adb.exe")) {
  if ($c -and (Test-Path $c)) { $adb = $c; break }
}
if (-not $adb) { $cmd = Get-Command adb -ErrorAction SilentlyContinue; if ($cmd) { $adb = $cmd.Source } }
if (-not $adb) { Stop-WithMessage "adb not found. Install Android SDK platform-tools (expected at $env:USERPROFILE\Android\Sdk\platform-tools)." }

# --- rebuild if stale ---
$needBuild = $Rebuild -or -not (Test-Path $apk)
if (-not $needBuild) {
  $apkTime = (Get-Item $apk).LastWriteTime
  $srcItems = @('src', 'data', 'addons', 'project.godot', 'export_presets.cfg') | ForEach-Object { Join-Path $root $_ } | Where-Object { Test-Path $_ }
  $newer = Get-ChildItem $srcItems -Recurse -File -ErrorAction SilentlyContinue | Where-Object { $_.LastWriteTime -gt $apkTime } | Select-Object -First 1
  if ($newer) { Write-Host "APK is older than $($newer.FullName.Substring($root.Length + 1)); rebuilding."; $needBuild = $true }
}
if ($needBuild) {
  Write-Host "Building Quest APK (takes a minute or two)..."
  $godot = & "$PSScriptRoot\find-godot.ps1"
  New-Item -ItemType Directory -Force -Path (Split-Path $apk) | Out-Null
  $before = if (Test-Path $apk) { (Get-Item $apk).LastWriteTime } else { [datetime]::MinValue }
  $exportArgs = @('--headless', '--path', $root)
  if (-not (Test-Path (Join-Path $root 'android\build'))) { $exportArgs += '--install-android-build-template' }
  $exportArgs += @('--export-debug', 'Quest', $apk)
  & $godot @exportArgs
  if (-not (Test-Path $apk) -or (Get-Item $apk).LastWriteTime -le $before) { Stop-WithMessage "Godot export failed; scroll up for the error. Nothing was installed." }
} else {
  Write-Host "APK is up to date ($((Get-Item $apk).LastWriteTime))."
}

# --- wait for an authorized headset ---
# Start the adb daemon detached: if it starts while this script's output is
# captured, it inherits the pipe and the caller waits forever.
Start-Process -FilePath $adb -ArgumentList 'start-server' -WindowStyle Hidden
Start-Sleep -Seconds 3
$deadline = (Get-Date).AddSeconds($WaitSeconds)
$hinted = ''
while ($true) {
  $lines = (& $adb devices) -split "`r?`n" | Select-Object -Skip 1 | Where-Object { $_ -match '\S' }
  $ready = $lines | Where-Object { $_ -match '\tdevice$' } | Select-Object -First 1
  if ($ready) { $serial = ($ready -split "`t")[0]; break }
  $state = if ($lines | Where-Object { $_ -match 'unauthorized' }) { 'unauthorized' } elseif ($lines | Where-Object { $_ -match 'offline' }) { 'offline' } else { 'none' }
  if ($state -ne $hinted) {
    switch ($state) {
      'unauthorized' { Write-Host "Put on the headset and accept 'Allow USB debugging' (tick 'Always allow from this computer'). Waiting..." -ForegroundColor Yellow }
      'offline'      { Write-Host "Headset is connected but offline: unplug and replug the USB cable. Waiting..." -ForegroundColor Yellow }
      'none'         { Write-Host "No headset found: plug the Quest in with a data USB-C cable, turn it on, and make sure Developer Mode is on. Waiting..." -ForegroundColor Yellow }
    }
    $hinted = $state
  }
  if ((Get-Date) -gt $deadline) {
    switch ($state) {
      'unauthorized' { Stop-WithMessage "Put on the headset and accept 'Allow USB debugging', then run this again." }
      'offline'      { Stop-WithMessage "Headset is offline: unplug and replug the USB cable, then run this again." }
      default        { Stop-WithMessage "No headset found: plug it in with a data USB-C cable, turn it on, enable Developer Mode, then run this again." }
    }
  }
  Start-Sleep -Seconds 2
}

# --- install + launch ---
Write-Host "Installing on headset $serial..."
$out = & $adb -s $serial install -r $apk 2>&1 | Out-String
if ($out -notmatch 'Success') {
  if ($out -match 'INSTALL_FAILED_UPDATE_INCOMPATIBLE') {
    Write-Host "Existing install was signed with a different key; removing it and retrying."
    & $adb -s $serial uninstall $package | Out-Null
    $out = & $adb -s $serial install -r $apk 2>&1 | Out-String
  }
  if ($out -notmatch 'Success') { Write-Host $out; Stop-WithMessage "Install failed (see adb output above). Keep the headset awake and plugged in, then run this again." }
}
Write-Host "Installed."
if (-not $NoLaunch) {
  & $adb -s $serial shell am force-stop $package | Out-Null
  & $adb -s $serial shell monkey -p $package -c android.intent.category.LAUNCHER 1 | Out-Null
  Write-Host "Bird Flight is starting in the headset. Put it on." -ForegroundColor Green
  Write-Host "(Also in the headset under Library > Unknown Sources.)"
}
