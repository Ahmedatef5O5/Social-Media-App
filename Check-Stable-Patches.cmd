@echo off
cd /d "%~dp0"
node scripts\shorebird-stable.mjs status --open
pause
