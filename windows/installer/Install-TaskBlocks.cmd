@echo off
rem Task Blocks: runs the installer with its temporary files in the app's own updates folder
rem instead of the Windows Temp folder, which App Control on some PCs blocks.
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
set "TMP=%APPDATA%\Task Blocks\task_blocks\updates\tmp"
set "TEMP=%TMP%"
if not exist "%TMP%" mkdir "%TMP%"
echo Installing from "%SETUP%"
echo with temporary files in "%TMP%"
start "" /wait "%SETUP%" %*
rmdir /s /q "%TMP%" 2>nul
endlocal
