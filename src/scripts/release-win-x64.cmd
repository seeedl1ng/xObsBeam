@echo off
setlocal
cd /d "%~dp0" || exit /b 1
set "ProjectName="
for %%I in ("..\*.csproj") do (
    if defined ProjectName exit /b 1
    set "ProjectName=%%~nI"
)
if not defined ProjectName exit /b 1
set "Publish=..\publish\win-x64"
set "Release=..\release\win-x64"
set "Plugin=%Release%\plugins\%ProjectName%"

rem Validate all inputs before replacing the previous release.
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0native-codecs.ps1" -RuntimeIdentifier win-x64 -Action Validate -SourceDirectory "%Publish%" || exit /b 1
if not exist "%Publish%\%ProjectName%.dll" exit /b 1
if not exist "..\locale\en-US.ini" exit /b 1

rem BEGIN OBS_LEGACY_PATHS
rem Remove both halves of old release builds before packaging the new layout.
for %%D in ("%Release%\obs-plugins" "%Release%\data") do (
    if exist "%%~D" rmdir /s /q "%%~D"
    if exist "%%~D" exit /b 1
)
rem END OBS_LEGACY_PATHS

rem Always clear the current plugin tree so obsolete files cannot enter a release.
if exist "%Plugin%" rmdir /s /q "%Plugin%"
if exist "%Plugin%" exit /b 1

rem Extract plugins\ into ProgramData\obs-studio or the portable OBS root.
rem Only ship the current codec inventory, not stale DLLs left in publish.
mkdir "%Plugin%\data\locale" || exit /b 1
copy /Y "%Publish%\%ProjectName%.dll" "%Plugin%\" || exit /b 1
if exist "%Publish%\%ProjectName%.pdb" (
    copy /Y "%Publish%\%ProjectName%.pdb" "%Plugin%\" || exit /b 1
)
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0native-codecs.ps1" -RuntimeIdentifier win-x64 -Action Copy -SourceDirectory "%Publish%" -DestinationPath "%Plugin%" || exit /b 1
copy /Y "..\locale\*.ini" "%Plugin%\data\locale\" || exit /b 1
