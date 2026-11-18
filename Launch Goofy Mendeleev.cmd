@echo off
setlocal
set "GOOFY_SHOW_LAUNCH_ERROR=1"
start "Goofy Mendeleev" /min powershell.exe -NoLogo -NoProfile -ExecutionPolicy RemoteSigned -File "%~dp0run.ps1" -Desktop
