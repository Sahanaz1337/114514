@echo off
setlocal EnableExtensions
cd /d "%~dp0"
call "%~dp0build-m3.cmd"
if errorlevel 1 exit /b 1
call "%~dp0run-m3.cmd"
exit /b %errorlevel%
