@echo off
setlocal
title Claude Push to Talk setup
set "SCRIPT=%~dp0ClaudePushToTalk.ahk"
if not exist "%SCRIPT%" (
    echo ClaudePushToTalk.ahk is missing. Unpack the whole folder first.
    goto failed
)

call :find_ahk
if not defined AHK (
    echo Installing AutoHotkey v2...
    winget install --id AutoHotkey.AutoHotkey --exact --source winget
    call :find_ahk
)
if not defined AHK (
    echo AutoHotkey v2 was not found. Install it from https://www.autohotkey.com and run this file again.
    goto failed
)

echo Adding the script to Windows startup...
powershell -NoProfile -Command "$ErrorActionPreference='Stop'; $s=(New-Object -ComObject WScript.Shell).CreateShortcut((Join-Path ([Environment]::GetFolderPath('Startup')) 'Claude Push to Talk.lnk')); $s.TargetPath=$env:AHK; $s.Arguments=[char]34+$env:SCRIPT+[char]34; $s.WorkingDirectory=Split-Path $env:SCRIPT; $s.Save()"
if errorlevel 1 (
    echo The startup shortcut could not be created.
    goto failed
)

start "" "%AHK%" "%SCRIPT%"
echo.
echo Done. The script is running and will start with Windows.
echo Point the mouse at Claude's message box and press Ctrl + Alt + F8 once.
echo.
pause
exit /b 0

:failed
echo.
pause
exit /b 1

:find_ahk
set "AHK="
if exist "%LocalAppData%\Programs\AutoHotkey\v2\AutoHotkey64.exe" set "AHK=%LocalAppData%\Programs\AutoHotkey\v2\AutoHotkey64.exe"
if exist "%ProgramFiles%\AutoHotkey\v2\AutoHotkey64.exe" set "AHK=%ProgramFiles%\AutoHotkey\v2\AutoHotkey64.exe"
exit /b 0
