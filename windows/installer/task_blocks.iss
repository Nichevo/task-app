; Item 126: the Windows installer, built by GitHub Actions after `flutter build windows`.
;   iscc /DAppVersion=1.15.2 windows\installer\task_blocks.iss
; It installs for the current user only (no administrator), in %LOCALAPPDATA%\Programs\Task Blocks.
; The tasks and settings live in %APPDATA%\Task Blocks and are never touched by it.
;
; The app updates itself (lib/updates.dart) by starting this installer with
;   /VERYSILENT /SUPPRESSMSGBOXES /NORESTART /UPDATE /RELAUNCH
;   /LOG=<its updates folder>\install.log /OLDEXE=<the running exe>
; and then closing. /UPDATE waits for the running copy to close; /RELAUNCH opens the app again.
; The app waits for the log to start before it closes, so it knows this part really runs (item 126 fix).
; If the update doesn't go through, the old app is opened again (DeinitializeSetup) and reads the
; log on its next start to say why.

#ifndef AppVersion
  #error Pass the version: /DAppVersion=1.2.3
#endif
#define AppName "Task Blocks"
#define AppExe "task_blocks.exe"
#define BuildDir "..\..\build\windows\x64\runner\Release"

[Setup]
; Never change the AppId: Windows uses it to know that a new version replaces the old one.
AppId={{6E1B6B4C-5B1A-4C7E-9E5D-3C2B7A0D9F41}
AppName={#AppName}
AppVersion={#AppVersion}
AppVerName={#AppName} {#AppVersion}
AppPublisher={#AppName}
AppPublisherURL=https://github.com/Nichevo/task-app
AppUpdatesURL=https://github.com/Nichevo/task-app/releases
DefaultDirName={localappdata}\Programs\{#AppName}
DefaultGroupName={#AppName}
DisableProgramGroupPage=yes
DisableDirPage=auto
PrivilegesRequired=lowest
PrivilegesRequiredOverridesAllowed=
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
OutputDir=..\..\build\installer
OutputBaseFilename=TaskBlocks_{#AppVersion}_x64-setup
SetupIconFile=..\runner\resources\app_icon.ico
UninstallDisplayIcon={app}\{#AppExe}
UninstallDisplayName={#AppName}
Compression=lzma2
SolidCompression=yes
WizardStyle=modern
; The app is closed by itself (an update) or by the person (see InitializeSetup), never by
; Windows' Restart Manager, which could close it before it has saved.
CloseApplications=no
RestartApplications=no

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"; Flags: unchecked

[Files]
Source: "{#BuildDir}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

; No [InstallDelete] of {app}\data (1.19.1): it ran before the files were copied, and when an
; update then stopped on a locked file, the rollback didn't bring the folder back, so the app
; couldn't start. Old files that the new version no longer has do no harm.

[Icons]
Name: "{autoprograms}\{#AppName}"; Filename: "{app}\{#AppExe}"
Name: "{autodesktop}\{#AppName}"; Filename: "{app}\{#AppExe}"; Tasks: desktopicon

[Registry]
; Reminders (1.19.0) may start the app with Windows; take that away with the app.
Root: HKCU; Subkey: "Software\Microsoft\Windows\CurrentVersion\Run"; ValueType: none; ValueName: "Task Blocks"; Flags: dontcreatekey uninsdeletevalue

[Run]
Filename: "{app}\{#AppExe}"; Description: "{cm:LaunchProgram,{#AppName}}"; Flags: nowait postinstall skipifsilent
; An update from inside the app: open it again, also though the install was silent.
Filename: "{app}\{#AppExe}"; Flags: nowait; Check: Relaunch

[Code]
// The single-instance mutex of windows/runner/single_instance.h. The OS frees it when the app ends.
const
  InstanceMutex = 'TaskBlocks.Instance';

var
  Installed: Boolean;

function HasSwitch(Name: String): Boolean;
var
  I: Integer;
begin
  Result := False;
  for I := 1 to ParamCount do
    if CompareText(ParamStr(I), Name) = 0 then Result := True;
end;

function Relaunch: Boolean;
begin
  Result := HasSwitch('/RELAUNCH');
end;

// A program that runs, or a DLL it has loaded, can't be opened for writing.
function FileFree(Path: String): Boolean;
var
  S: TFileStream;
begin
  Result := True;
  if not FileExists(Path) then Exit;
  try
    S := TFileStream.Create(Path, fmOpenReadWrite or fmShareExclusive);
    S.Free;
  except
    Result := False;
  end;
end;

// The folder this installs into: the one the app asked for (/DIR), else the earlier install's,
// else the default.
function TargetDir: String;
begin
  Result := ExpandConstant('{param:DIR|}');
  if Result = '' then
    if not RegQueryStringValue(HKCU, 'Software\Microsoft\Windows\CurrentVersion\Uninstall\{6E1B6B4C-5B1A-4C7E-9E5D-3C2B7A0D9F41}_is1',
      'Inno Setup: App Path', Result) then Result := '';
  if Result = '' then Result := ExpandConstant('{localappdata}\Programs\{#AppName}');
  Result := RemoveQuotes(Result);
end;

// Item 126 fix (1.19.1): every exe and DLL in the folder must be free, not only the exe and the
// one-copy lock. An app that crashed while closing can be kept by Windows for its error report,
// with its DLLs still loaded, after the lock is gone.
function FolderFree(Dir: String): Boolean;
var
  F: TFindRec;
begin
  Result := FileFree(AddBackslash(Dir) + '{#AppExe}');
  if not Result then Exit;
  if FindFirst(AddBackslash(Dir) + '*.dll', F) then
  try
    repeat
      if not FileFree(AddBackslash(Dir) + F.Name) then
      begin
        Log('Still in use: ' + F.Name);
        Result := False;
        Exit;
      end;
    until not FindNext(F);
  finally
    FindClose(F);
  end;
end;

// Waits up to [Seconds] for the app to close and its files to be free.
function WaitForApp(Seconds: Integer): Boolean;
var
  I: Integer;
  Dir: String;
begin
  Dir := TargetDir;
  Log('Waiting for the files in ' + Dir + ' to be free.');
  for I := 1 to Seconds * 4 do
  begin
    if (not CheckForMutexes(InstanceMutex)) and FolderFree(Dir) then
    begin
      Result := True;
      Exit;
    end;
    Sleep(250);
  end;
  Result := False;
end;

function InitializeSetup: Boolean;
begin
  Result := True;
  if HasSwitch('/UPDATE') then
  begin
    // The app saves, starts this, and closes: wait for it. If it never closes, change nothing.
    Result := WaitForApp(60);
    if not Result then Log('Task Blocks did not close; nothing was installed.');
    Exit;
  end;
  while CheckForMutexes(InstanceMutex) do
  begin
    if WizardSilent then
    begin
      Result := WaitForApp(30);
      Exit;
    end;
    if MsgBox('Task Blocks is open. Close it (your tasks are saved), then press OK. If its icon is by the clock, right-click it there and choose Quit.', mbInformation, MB_OKCANCEL) = IDCANCEL then
    begin
      Result := False;
      Exit;
    end;
  end;
  Result := WaitForApp(15);
end;

procedure CurStepChanged(CurStep: TSetupStep);
begin
  if CurStep = ssPostInstall then Installed := True;
end;

// Item 126 fix: an update that didn't go through opens the old app again, so it isn't just gone.
procedure DeinitializeSetup;
var
  Old: String;
  Code: Integer;
begin
  if Installed or not Relaunch then Exit;
  Old := ExpandConstant('{param:OLDEXE|}');
  if (Old = '') or not FileExists(Old) then
    Old := ExpandConstant('{localappdata}\Programs\{#AppName}\{#AppExe}');
  Log('The update did not go through; opening ' + Old + ' again.');
  if FileExists(Old) then Exec(Old, '', '', SW_SHOWNORMAL, ewNoWait, Code);
end;
