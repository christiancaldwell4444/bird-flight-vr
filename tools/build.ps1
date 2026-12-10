# Exports the slice: Windows (PC VR over Link / Air Link) and Android (Quest standalone).
param([switch]$WindowsOnly)
$root = Split-Path -Parent $PSScriptRoot
$godot = & "$PSScriptRoot\find-godot.ps1"
New-Item -ItemType Directory -Force -Path "$root\builds\windows", "$root\builds\quest" | Out-Null
& $godot --headless --path $root --export-release "Windows PCVR" "$root\builds\windows\BirdFlight.exe"
if (-not $WindowsOnly) {
  & $godot --headless --path $root --install-android-build-template --export-debug "Quest" "$root\builds\quest\BirdFlight.apk"
}
Get-ChildItem "$root\builds" -Recurse -File | Select-Object FullName, Length, LastWriteTime
