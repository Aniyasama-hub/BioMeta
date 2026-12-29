@echo off
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0launcher\setup.ps1" %*
set "setup_exit=%errorlevel%"
if "%~1"=="" pause
exit /b %setup_exit%
