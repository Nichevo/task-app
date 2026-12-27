# Item 124: checks on a built task_blocks.exe that the window comes back where it was, for GitHub
# Actions. It closes the app and changes its saved place, so it refuses to run anywhere else.
param([Parameter(Mandatory)][string]$Exe)
$ErrorActionPreference = 'Stop'
if ($env:GITHUB_ACTIONS -ne 'true') { throw 'Only for GitHub Actions: this changes the saved window place.' }

Add-Type -Namespace P -Name U -MemberDefinition @'
[StructLayout(LayoutKind.Sequential)] public struct R { public int L, T, Rt, B; }
[DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern IntPtr FindWindow(string cls, string title);
[DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr w, int cmd);
[DllImport("user32.dll")] public static extern bool IsIconic(IntPtr w);
[DllImport("user32.dll")] public static extern bool IsZoomed(IntPtr w);
[DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr w);
[DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr w, out R r);
[DllImport("user32.dll")] public static extern bool SetWindowPos(IntPtr w, IntPtr after, int x, int y, int cx, int cy, uint flags);
[DllImport("user32.dll")] public static extern bool PostMessage(IntPtr w, uint msg, IntPtr a, IntPtr b);
[DllImport("user32.dll")] public static extern int GetSystemMetrics(int index);
'@
$Exe = (Resolve-Path $Exe).Path
$key = 'HKCU:\Software\TaskBlocks'

function Window { [P.U]::FindWindow('FLUTTER_RUNNER_WIN32_WINDOW', 'Task Blocks') }
function Place {
  $r = New-Object P.U+R
  [void][P.U]::GetWindowRect((Window), [ref]$r)
  "$($r.L),$($r.T) $($r.Rt - $r.L)x$($r.B - $r.T)"
}
function Wait-For([string]$What, [scriptblock]$Test, [int]$Seconds = 60) {
  $end = (Get-Date).AddSeconds($Seconds)
  while ((Get-Date) -lt $end) {
    if (& $Test) { Write-Host "ok    $What"; return }
    Start-Sleep -Milliseconds 200
  }
  throw "FAILED: $What (window at $(Place), fills the screen: $([P.U]::IsZoomed((Window))))"
}
function Open-App([string]$What, [string[]]$With = @()) {
  if ($With) { Start-Process $Exe $With } else { Start-Process $Exe }
  Wait-For "$What" { (Window) -ne [IntPtr]::Zero -and [P.U]::IsWindowVisible((Window)) }
}
function Close-App {
  [void][P.U]::PostMessage((Window), 0x10, [IntPtr]::Zero, [IntPtr]::Zero)
  Wait-For 'closed' { -not (Get-Process task_blocks -ErrorAction SilentlyContinue) }
}
function Move-App([int]$X, [int]$Y, [int]$W, [int]$H) {
  [void][P.U]::SetWindowPos((Window), [IntPtr]::Zero, $X, $Y, $W, $H, 0x14)
}

Write-Host "info  screen $([P.U]::GetSystemMetrics(0))x$([P.U]::GetSystemMetrics(1))"
Remove-Item $key -Recurse -ErrorAction SilentlyContinue
# Item 131: here closing the window closes the app (tool/background_check.ps1 tries the other way).
New-Item 'HKCU:\Software\TaskBlocks' -Force | Out-Null
Set-ItemProperty 'HKCU:\Software\TaskBlocks' KeepRunning 0 -Type DWord
Open-App 'first start'
Write-Host "info  first place $(Place)"

Move-App 90 70 760 540
Close-App
Open-App 'started again'
Wait-For 'the window is where it was' { (Place) -eq '90,70 760x540' } 10

[void][P.U]::ShowWindow((Window), 3)
Wait-For 'it fills the screen' { [P.U]::IsZoomed((Window)) } 10
Close-App
Open-App 'started again'
Wait-For 'it fills the screen again' { [P.U]::IsZoomed((Window)) } 10
Close-App
# Item 123: a tick on Window Dock starts the app minimised.
Open-App 'started minimised' 'taskblocks://done?id=none'
Wait-For 'minimised' { [P.U]::IsIconic((Window)) } 10
Start-Sleep 1
[void][P.U]::ShowWindow((Window), 9)
Wait-For 'it fills the screen once it is brought up' { [P.U]::IsZoomed((Window)) } 10
[void][P.U]::ShowWindow((Window), 9)
Wait-For 'and goes back to the size it had' { (Place) -eq '90,70 760x540' } 10

[void][P.U]::ShowWindow((Window), 6)
Wait-For 'minimised' { [P.U]::IsIconic((Window)) } 10
Close-App
Open-App 'started again after closing it minimised'
Wait-For 'the window is up, where it was' { -not [P.U]::IsIconic((Window)) -and (Place) -eq '90,70 760x540' } 10

# As if its screen had been taken away.
Move-App 9000 9000 760 540
Close-App
Open-App 'started again'
Wait-For 'the window is on the screen' {
  $r = New-Object P.U+R
  [void][P.U]::GetWindowRect((Window), [ref]$r)
  $r.L -ge 0 -and $r.T -ge 0 -and $r.L -lt [P.U]::GetSystemMetrics(0) - 100 -and $r.T -lt [P.U]::GetSystemMetrics(1) - 100
} 10
Close-App
