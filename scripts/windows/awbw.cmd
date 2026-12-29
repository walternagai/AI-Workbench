@echo off
rem awbw.cmd - cmd.exe shim for awbw.ps1 (same directory).
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0awbw.ps1" %*
exit /b %ERRORLEVEL%
