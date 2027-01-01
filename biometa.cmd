@echo off
setlocal DisableDelayedExpansion
powershell.exe -NoLogo -NoProfile -NonInteractive -ExecutionPolicy Bypass -File "%~dp0biometa.ps1" --biometa-cmd %*
exit /b %errorlevel%
