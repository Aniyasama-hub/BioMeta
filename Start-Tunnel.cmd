@echo off
setlocal
cd /d "%~dp0"
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0launcher\cloudflare-tunnel.ps1" %*
if errorlevel 1 (
  echo.
  echo Tunnel exited with an error. Check the messages above.
  pause
  exit /b 1
)
