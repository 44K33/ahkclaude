@echo off
powershell -NoProfile -Command "Remove-Item -LiteralPath (Join-Path ([Environment]::GetFolderPath('Startup')) 'Claude Push to Talk.lnk') -ErrorAction SilentlyContinue"
echo The script no longer starts with Windows.
echo To stop it now, right click the green H icon and choose Exit.
pause
