@echo off
cd /d "%~dp0"
node scripts\shorebird-stable.mjs publish --open
echo.
echo Finished with exit code %errorlevel%. Review the status page and log.
pause
