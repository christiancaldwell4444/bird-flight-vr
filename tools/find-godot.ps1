# Finds the Godot console executable. Set $env:GODOT to override.
if ($env:GODOT -and (Test-Path $env:GODOT)) { return $env:GODOT }
$cands = @()
$cands += Get-ChildItem -Path "$env:LOCALAPPDATA\Microsoft\WinGet\Packages", "$env:ProgramFiles", "$env:USERPROFILE\Godot", "$env:LOCALAPPDATA\Godot" -Recurse -Filter "Godot*_console.exe" -ErrorAction SilentlyContinue
$cmd = Get-Command "godot*" -ErrorAction SilentlyContinue | Select-Object -First 1
if ($cands.Count -gt 0) { return ($cands | Sort-Object LastWriteTime -Descending | Select-Object -First 1).FullName }
if ($cmd) { return $cmd.Source }
throw "Godot not found. Install it (winget install GodotEngine.GodotEngine) or set GODOT to its console exe."
