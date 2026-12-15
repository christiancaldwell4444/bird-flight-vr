# One-command QA for the bird flight slice.
# Runs: import, unit tests (gdUnit4), bot scenarios with comfort lint, screenshots.
# Never trusts exit codes alone: every stage must leave a fresh result file.
param([switch]$SkipShots)
$ErrorActionPreference = "Continue"
$root = Split-Path -Parent $PSScriptRoot
$godot = & "$PSScriptRoot\find-godot.ps1"
$out = Join-Path $root "qa-out"
if (Test-Path $out) { Remove-Item $out -Recurse -Force }
New-Item -ItemType Directory -Path $out | Out-Null
# Keep Godot from importing QA output (CSVs became translation resources and broke exports).
New-Item -ItemType File -Path (Join-Path $out ".gdignore") | Out-Null
$start = Get-Date
$stages = [ordered]@{}

Write-Host "== Import"
& $godot --headless --path $root --import 2>&1 | Tee-Object "$out\import.log" | Out-Null
$stages["import"] = -not (Select-String -Path "$out\import.log" -Pattern "SCRIPT ERROR|Parse Error|Failed to load" -Quiet)

Write-Host "== Unit tests"
& $godot --headless --path $root --xr-mode off -s -d res://addons/gdUnit4/bin/GdUnitCmdTool.gd -a res://tests --ignoreHeadlessMode -rd "$out\gdunit" -c 2>&1 | Tee-Object "$out\unit.log" | Out-Null
$xml = Get-ChildItem "$out\gdunit" -Recurse -Filter "results.xml" -ErrorAction SilentlyContinue | Select-Object -First 1
if ($xml -and $xml.LastWriteTime -gt $start) {
  [xml]$x = Get-Content $xml.FullName
  $t = $x.testsuites
  $stages["unit"] = ([int]$t.failures -eq 0 -and [int]$t.errors -eq 0 -and [int]$t.tests -gt 0)
  Write-Host ("   tests {0}, failures {1}, errors {2}" -f $t.tests, $t.failures, $t.errors)
} else { $stages["unit"] = $false; Write-Host "   no fresh results.xml: tests did not run" }

Write-Host "== Bot scenarios + comfort lint"
& $godot --headless --path $root --xr-mode off --fixed-fps 72 res://src/qa/qa_runner.tscn 2>&1 | Tee-Object "$out\scenarios.log" | Out-Null
$res = Join-Path $out "results.json"
if ((Test-Path $res) -and (Get-Item $res).LastWriteTime -gt $start) {
  $j = Get-Content $res -Raw | ConvertFrom-Json
  $stages["scenarios"] = ($j.pass -and $j.scenarios_run -eq $j.scenarios_expected)
  Write-Host ("   {0} of {1} run, pass={2}" -f $j.scenarios_run, $j.scenarios_expected, $j.pass)
} else { $stages["scenarios"] = $false; Write-Host "   no fresh results.json: scenarios did not run" }
if (Select-String -Path "$out\scenarios.log" -Pattern "SCRIPT ERROR" -Quiet) { $stages["scenarios"] = $false; Write-Host "   script errors in scenarios.log" }

if (-not $SkipShots) {
  Write-Host "== Screenshots"
  & $godot --path $root --xr-mode off --resolution 1280x720 res://src/qa/shots.tscn 2>&1 | Tee-Object "$out\shots.log" | Out-Null
  $shots = Get-ChildItem "$out\shots" -Filter *.png -ErrorAction SilentlyContinue | Where-Object { $_.LastWriteTime -gt $start }
  $stages["shots"] = ($shots.Count -ge 8)
  Write-Host ("   {0} shots" -f $shots.Count)
}

$summary = $stages.GetEnumerator() | ForEach-Object { "{0}: {1}" -f $_.Key, $(if ($_.Value) {"PASS"} else {"FAIL"}) }
$summary | Set-Content "$out\stages.txt"
Write-Host "== Summary"; $summary | ForEach-Object { Write-Host "   $_" }
if ($stages.Values -contains $false) { exit 1 } else { exit 0 }
