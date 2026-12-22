@echo off
rem Shows the aircraft received by the readsb that "Start feeding RealTraffic" runs.
rem Set READSB_DRY_RUN=1 to print the viewadsb command instead of running it.

setlocal EnableExtensions DisableDelayedExpansion
title RealTraffic feeder: received aircraft
cd /d "%~dp0"

if exist "bin\viewadsb.exe" goto extracted
echo The file bin\viewadsb.exe is missing. Extract the whole zip file first.
if not "%READSB_DRY_RUN%"=="1" pause
exit /b 1

:extracted
rem viewadsb connects to 127.0.0.1 port 30005 on its own
if not "%READSB_DRY_RUN%"=="1" goto run
echo Dry run, this is the command:
echo bin\viewadsb.exe
exit /b 0

:run
echo Connecting to readsb on this PC. "Start feeding RealTraffic.bat" has to be running.
echo Keys: f shows the status of the feed and back, s sorts the list, Ctrl-C ends the view.
timeout /t 3 /nobreak >nul
rem let the Cygwin runtime choose the terminal type
set "TERM="
bin\viewadsb.exe
echo.
pause
