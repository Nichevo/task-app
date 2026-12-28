@echo off
rem Task Blocks: runs the installer from the app's own updates folder, with its temporary files
rem there too, instead of Downloads and the Windows Temp folder, which App Control on some PCs blocks.
rem Put this file in the same folder as TaskBlocks_<version>_x64-setup.exe and double-click it.
setlocal
set "HERE=%~dp0"
set "SETUP="
for %%f in ("%HERE%TaskBlocks_*_x64-setup.exe") do set "SETUP=%%~ff"
if not defined SETUP (
  echo Put this file in the same folder as TaskBlocks_^<version^>_x64-setup.exe, then run it again.
  pause
  exit /b 1
)
set "UPD=%APPDATA%\Task Blocks\task_blocks\updates"
set "TMP=%UPD%\tmp"
set "TEMP=%TMP%"
if not exist "%TMP%" mkdir "%TMP%"
for %%f in ("%SETUP%") do set "NAME=%%~nxf"
copy /y "%SETUP%" "%UPD%\%NAME%" >nul
echo Installing "%NAME%" from "%UPD%"
start "" /wait "%UPD%\%NAME%" %*
del "%UPD%\%NAME%" 2>nul
rmdir /s /q "%TMP%" 2>nul
endlocal
