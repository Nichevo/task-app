# Item 131: tries running by the clock and a reminder on a built task_blocks.exe, for GitHub
# Actions. It replaces the app's saved tasks with a made-up one and changes its choices, so it
# refuses to run anywhere else.
param([Parameter(Mandatory)][string]$Exe)
$ErrorActionPreference = 'Stop'
if ($env:GITHUB_ACTIONS -ne 'true') { throw 'Only for GitHub Actions: this overwrites the saved tasks.' }

Add-Type -Namespace B -Name U -MemberDefinition @'
[DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern IntPtr FindWindow(string cls, string title);
[DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr w);
[DllImport("user32.dll")] public static extern bool PostMessage(IntPtr w, uint msg, IntPtr a, IntPtr b);
'@
$Exe = (Resolve-Path $Exe).Path
$key = 'HKCU:\Software\TaskBlocks'
$data = Join-Path $env:APPDATA 'Task Blocks\task_blocks'
# The message the icon sends (windows/runner/background.cpp), with a click and a right-click.
$icon = 0x8054; $click = 0x400; $rightClick = 0x7B

function Window { [B.U]::FindWindow('FLUTTER_RUNNER_WIN32_WINDOW', 'Task Blocks') }
function Shown { [B.U]::IsWindowVisible((Window)) }
function Copies { @(Get-Process task_blocks -ErrorAction SilentlyContinue).Count }
function Send([uint32]$Message, [int]$A = 0, [int]$B = 0) { [void][B.U]::PostMessage((Window), $Message, [IntPtr]$A, [IntPtr]$B) }
function Wait-For([string]$What, [scriptblock]$Test, [int]$Seconds = 30) {
  $end = (Get-Date).AddSeconds($Seconds)
  while ((Get-Date) -lt $end) {
    $ok = $false
    try { $ok = & $Test } catch { }
    if ($ok) { Write-Host "ok    $What"; return }
    Start-Sleep -Milliseconds 200
  }
  throw "FAILED: $What (copies running: $(Copies), window: $(Window), on show: $(Shown))"
}
# What the app has in Windows' notification list. Only Windows PowerShell can ask for it.
function Popups {
  powershell.exe -NoProfile -Command {
    [void][Windows.UI.Notifications.ToastNotificationManager, Windows.UI.Notifications, ContentType = WindowsRuntime]
    foreach ($t in [Windows.UI.Notifications.ToastNotificationManager]::History.GetHistory('TaskBlocks.App')) { $t.Content.GetXml() }
  }
}

Get-Process task_blocks -ErrorAction SilentlyContinue | Stop-Process -Force
Remove-Item $key -Recurse -ErrorAction SilentlyContinue
New-Item -ItemType Directory -Force $data | Out-Null
$due = (Get-Date).AddSeconds(75).ToString('yyyy-MM-ddTHH:mm:ss.fff')
@{ active = @(@{ id = 'b-1'; title = 'Made-up task with a time'; notes = ''; createdAt = '2026-01-01T09:00:00.000'; dueAt = $due }); archived = @() } |
  ConvertTo-Json -Depth 5 | Set-Content -Encoding utf8NoBOM (Join-Path $data 'tasks.json')

# 1. As Windows starts it: no window, until the icon is clicked.
Start-Process $Exe '--hidden'
Wait-For 'started' { (Window) -ne [IntPtr]::Zero } 60
Wait-For 'the app can show notifications' { Test-Path 'HKCU:\Software\Classes\AppUserModelId\TaskBlocks.App' } 60
Start-Sleep 5
if (Shown) { throw 'FAILED: the window came up though it was started hidden' }
Write-Host 'ok    started without its window'
Start-Process $Exe '--hidden'
Start-Sleep 3
if ((Shown) -or (Copies) -ne 1) { throw 'FAILED: started hidden again, the running one came up' }
Write-Host 'ok    started hidden again, nothing changes'
Send $icon 0 $click
Wait-For 'a click on the icon opens the window' { Shown }

# 2. Closing the window leaves it running, and a start brings it back.
Send 0x10
Wait-For 'closed' { -not (Shown) }
Start-Sleep 2
if ((Copies) -ne 1) { throw 'FAILED: closing the window ended the app' }
Write-Host 'ok    still running'
Start-Process $Exe
Wait-For 'starting it again brings the window back' { (Shown) -and (Copies) -eq 1 }
Send 0x10
Wait-For 'closed again' { -not (Shown) }

# 3. The reminder comes up with the window closed.
Wait-For 'the reminder came up' { (Popups) -match 'Made-up task with a time' } 100

# 4. Quit in the icon's menu ends it, and takes its notifications along.
$x = 200 + (200 -shl 16)
Send $icon $x $rightClick
Wait-For 'the menu opens' { [B.U]::FindWindow('#32768', $null) -ne [IntPtr]::Zero }
[void][B.U]::PostMessage([B.U]::FindWindow('#32768', $null), 0x102, [IntPtr][int][char]'q', [IntPtr]::Zero)
Wait-For 'Quit ends the app' { (Copies) -eq 0 }
if ((Popups) -match 'Made-up task') { throw 'FAILED: the reminder stayed though its buttons no longer work' }
Write-Host 'ok    the reminder is gone'
Remove-Item $key -Recurse -ErrorAction SilentlyContinue
Write-Host 'All background checks passed.'
