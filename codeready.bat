@echo off
title CodeReady
net session >nul 2>&1
if %errorLevel% neq 0 (
    echo   CodeReady needs administrator rights. Windows will ask for them now.
    powershell -NoProfile -Command "Start-Process -FilePath '%~f0' -Verb RunAs"
    exit /b
)
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0codeready.ps1" %*
echo.
echo   Press any key to close.
pause > nul
