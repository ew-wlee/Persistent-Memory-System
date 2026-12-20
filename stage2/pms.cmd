@echo off
setlocal
if /I "%~1"=="baseline" goto start
if /I "%~1"=="connected" goto start
if /I "%~1"=="status" goto exercise
if /I "%~1"=="reveal" goto exercise
if /I "%~1"=="change" goto exercise
if /I "%~1"=="forget" goto exercise
if /I "%~1"=="prepare" goto exercise
if /I "%~1"=="config" goto exercise
echo Usage: pms.cmd baseline ^| connected ^| status ^| reveal ^| change ^| forget ^| prepare ^| config
exit /b 2
:start
powershell.exe -NoProfile -File "%~dp0start.ps1" -Mode "%~1"
exit /b %ERRORLEVEL%
:exercise
powershell.exe -NoProfile -File "%~dp0blind.ps1" -Action "%~1"
exit /b %ERRORLEVEL%
