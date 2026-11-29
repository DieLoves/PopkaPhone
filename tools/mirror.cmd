@echo off
rem NaomiPhone Mirror on Windows from the repository (docs/STREAM.md; Electron: cd mirror ^&^& npm install).
rem   tools\mirror.cmd                 - window to the phone (SSH, like tools/mirror on Mac)
rem   tools\mirror.cmd sim             - window to the phone simulator (tools\mirror-sim\sim.js must be running)
setlocal
set "ROOT=%~dp0.."
set "ELECTRON=%ROOT%\mirror\node_modules\electron\dist\electron.exe"
if not exist "%ELECTRON%" (
  echo Electron is missing: run "cd mirror && npm install" first 1>&2
  exit /b 1
)
if /i "%~1"=="sim" (
  set "NAOMI_MIRROR_DIRECT=127.0.0.1:8478,127.0.0.1:8488"
  shift
)
"%ELECTRON%" "%ROOT%\mirror" %1 %2 %3 %4 %5 %6 %7 %8 %9
