@echo off
setlocal
cd /d "%~dp0.." || exit /b 1
set "arch=x64"
if /i "%PROCESSOR_ARCHITECTURE%"=="ARM64" set "arch=ARM64"
if /i "%PROCESSOR_ARCHITEW6432%"=="ARM64" set "arch=ARM64"
set "out=dist\win-x64"
if "%arch%"=="ARM64" set "out=dist\win-arm64"
dotnet restore Vylmo.csproj --locked-mode -p:Platform=%arch% || exit /b 1
dotnet publish Vylmo.csproj --no-restore -c Release -p:Platform=%arch% --self-contained true -o "%out%" || exit /b 1
if not exist "%out%\Vylmo.exe" exit /b 1
if not exist "%out%\libmpv-2.dll" exit /b 1
echo Built %out%\Vylmo.exe
