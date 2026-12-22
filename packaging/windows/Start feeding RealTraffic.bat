@echo off
rem Receives ADS-B with an RTL-SDR dongle and feeds RealTraffic.
rem Set READSB_DRY_RUN=1 to print the readsb command instead of running it.

setlocal EnableExtensions DisableDelayedExpansion
title RealTraffic feeder
cd /d "%~dp0"

echo.
echo RealTraffic feeder
echo ==================
echo.

if exist "bin\readsb.exe" goto extracted
echo The file bin\readsb.exe is missing. If you opened the zip file by double-clicking
echo it, close it again, right-click the zip file, choose "Extract All" and run this
echo script from the extracted folder.
echo.
if not "%READSB_DRY_RUN%"=="1" pause
exit /b 1

:extracted
set "UUID_FILE=realtraffic_uuid.txt"
set "RT_UUID="
if not exist "%UUID_FILE%" goto ask
set /p RT_UUID=<"%UUID_FILE%"
call :check
if not errorlevel 1 goto have_uuid
echo The feeder UUID stored in %UUID_FILE% is not valid, please enter it again.

:ask
echo Your feeder UUID tells RealTraffic which account this feed belongs to.
echo Copy it from https://www.flyrealtraffic.com/account/feeder
echo.
set "TRIES=0"

:ask_again
set "RT_UUID="
set /p "RT_UUID=Paste your feeder UUID (right-click pastes) and press Enter: "
call :check
if not errorlevel 1 goto save
echo That does not look like a UUID. It has this form: 01234567-89ab-cdef-0123-456789abcdef
set /a TRIES+=1
if %TRIES% lss 5 goto ask_again
echo No valid UUID entered.
if not "%READSB_DRY_RUN%"=="1" pause
exit /b 1

:save
rem only hex digits, dashes and spaces are left at this point
set "RT_UUID=%RT_UUID: =%"
>"%UUID_FILE%" echo %RT_UUID%
if exist "%UUID_FILE%" (
    echo Saved in %UUID_FILE%, I will not ask again. Delete that file to enter another one.
) else (
    echo Could not save the UUID in %UUID_FILE%, I will have to ask again next time.
)
echo.

:have_uuid
set "RT_UUID=%RT_UUID: =%"
set "READSB_CMD=bin\readsb.exe --quiet --device-type rtlsdr --gain auto --net --net-bind-address 127.0.0.1 --net-bo-port 30005 --net-connector feed.flyrealtraffic.com,30004,beast_reduce_plus_out,uuid=%RT_UUID%"

if not "%READSB_DRY_RUN%"=="1" goto run
echo Dry run, this is the command:
echo %READSB_CMD%
exit /b 0

:run
echo Starting the receiver and sending what it hears to RealTraffic.
echo - Leave this window open while you feed. Closing it stops the feed.
echo - To stop, press Ctrl-C in this window and answer Y.
echo - To see the aircraft you receive, open "View traffic (viewadsb).bat".
echo - If the internet connection drops, readsb reconnects by itself.
echo.
%READSB_CMD%
set "STATUS=%ERRORLEVEL%"
echo.
if "%STATUS%"=="0" (
    echo Stopped. You are no longer feeding.
    pause
    exit /b 0
)
echo readsb ended with an error (status %STATUS%), the reason is in the lines above.
echo - "no supported devices found": plug in the RTL-SDR dongle. If it is plugged in,
echo   the WinUSB driver is missing: install it with Zadig, see README.txt.
echo - "error opening the RTLSDR device": the driver is missing, or another program is
echo   using the dongle.
echo.
pause
exit /b %STATUS%

:check
rem errorlevel 0 if RT_UUID is a UUID, spaces around it are fine
"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -Command "if ([string]$env:RT_UUID -match '^ *[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12} *$') { exit 0 } else { exit 1 }" <nul
exit /b %ERRORLEVEL%
