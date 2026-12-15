# Reads sessions\ (see pull-sessions.ps1) and writes sessions\scan.md in plain language.
# The QA report includes the latest scan under "From your last play sessions".
$root = Split-Path -Parent $PSScriptRoot
$godot = & "$PSScriptRoot\find-godot.ps1"
& $godot --headless --path $root -s res://src/qa/session_scan.gd -- --dir=res://sessions 2>&1 | Where-Object { $_ -notmatch "^WARNING|^\s+at:" }
