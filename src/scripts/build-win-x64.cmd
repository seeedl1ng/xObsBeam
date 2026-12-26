@echo off
setlocal
cd /d "%~dp0.." || exit /b 1
dotnet publish -c Release -o publish\win-x64 -r win-x64 /p:DefineConstants=WINDOWS /p:NativeLib=Shared /p:SelfContained=true
exit /b %ERRORLEVEL%
pause
