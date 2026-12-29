@echo off
setlocal
if exist "D:\Python\python.exe" (
  "D:\Python\python.exe" "%~dp0web_viewer\server.py" %*
) else (
  py -3 "%~dp0web_viewer\server.py" %*
)
if errorlevel 1 pause
