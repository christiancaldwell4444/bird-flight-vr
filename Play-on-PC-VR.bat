@echo off
rem PC VR over Quest Link / Air Link. Put the headset on and start Link first
rem (headset: Quick Settings > Link), then double-click this.
set EXE=%~dp0builds\windows\BirdFlight.exe
if not exist "%EXE%" (
  echo Windows build missing. Building it now...
  powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0tools\build.ps1" -WindowsOnly
)
if not exist "%EXE%" (
  echo FAILED: could not build builds\windows\BirdFlight.exe
  pause
  exit /b 1
)
start "" "%EXE%"
