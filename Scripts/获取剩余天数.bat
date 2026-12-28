@echo off
setlocal
set "DISTRO=ubuntu2404ai"
if not "%~1"=="" set "DISTRO=%~1"
wsl.exe -d %DISTRO% -- bash -lc "bash '/mnt/e/projects/xcodes/xcode-videos/Scripts/sign-ttl.sh'"
echo.
echo DONE - press any key
pause >nul
