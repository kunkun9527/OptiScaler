@echo off
set PSModulePath=
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0sign-optiscaler.ps1"
echo.
pause
