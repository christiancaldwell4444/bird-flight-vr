@echo off
rem Double-click: rebuild if needed, install on the Quest over USB, and start the game.
rem Add -Rebuild to force a fresh build, e.g.  Play-on-Quest.bat -Rebuild
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0tools\play-quest.ps1" %*
echo.
pause
