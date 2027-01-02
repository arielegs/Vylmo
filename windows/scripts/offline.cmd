@echo off
setlocal
cd /d "%~dp0..\.." || exit /b 1
set "root=%CD%"
if not exist "nuget\endpne.libmpv.windows.0.41.0.nupkg" (
    echo Extract this update next to the nuget folder from the offline kit.
    pause
    exit /b 1
)
if not exist "windows\Vylmo.csproj" goto fail
set "NuGetAudit=false"
set "arch=x64"
if /i "%PROCESSOR_ARCHITECTURE%"=="ARM64" set "arch=arm64"
if /i "%PROCESSOR_ARCHITEW6432%"=="ARM64" set "arch=arm64"
call windows\scripts\build.cmd > "%root%\build.log" 2>&1
if errorlevel 1 goto fail
start "" "%root%\windows\dist\win-%arch%\Vylmo.exe"
exit /b 0
:fail
if exist "%root%\build.log" type "%root%\build.log"
echo Build failed. See build.log in the offline kit folder.
pause
exit /b 1
