@echo off
setlocal
if not defined PROCESSOR_ARCHITECTURE set "PROCESSOR_ARCHITECTURE=AMD64"
title AX7021 - Download and Start
"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -ExecutionPolicy Bypass -File "%~dp0Vitis\download_all.ps1" %*
set "DOWNLOAD_RC=%ERRORLEVEL%"
echo.
if "%DOWNLOAD_RC%"=="0" (
  echo Command completed. CheckOnly skips board programming and the viewer.
) else (
  echo Download failed. Read the error and log above. Exit code: %DOWNLOAD_RC%
)
if not "%AX7021_NO_PAUSE%"=="1" pause
exit /b %DOWNLOAD_RC%
