# Item 123: tries the Window Dock links on a built task_blocks.exe, for GitHub Actions.
# It replaces the app's saved tasks with made-up ones, so it refuses to run anywhere else.
param([Parameter(Mandatory)][string]$Exe)
$ErrorActionPreference = 'Stop'
if ($env:GITHUB_ACTIONS -ne 'true') { throw 'Only for GitHub Actions: this overwrites the saved tasks.' }

Add-Type -Namespace W -Name U -MemberDefinition @'
[DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern IntPtr FindWindow(string cls, string title);
[DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr w, int cmd);
[DllImport("user32.dll")] public static extern bool IsIconic(IntPtr w);
[DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr w);
[DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
[DllImport("user32.dll")] public static extern bool PostMessage(IntPtr w, uint msg, IntPtr a, IntPtr b);
'@
$Exe = (Resolve-Path $Exe).Path
$data = Join-Path $env:APPDATA 'Task Blocks\task_blocks'
$dock = Join-Path $env:LOCALAPPDATA 'WindowDock'
$feed = Join-Path $dock 'feeds\taskblocks.json'
New-Item -ItemType Directory -Force $data, $dock | Out-Null
$tasks = foreach ($n in 1..4) {
  @{ id = "t-$n"; title = "Made-up task $n"; notes = ''; createdAt = '2026-01-01T09:00:00.000'; starred = $true }
}
@{ active = @($tasks); archived = @() } | ConvertTo-Json -Depth 5 | Set-Content -Encoding utf8NoBOM (Join-Path $data 'tasks.json')

function Wait-For([string]$What, [scriptblock]$Test, [int]$Seconds = 30) {
  $end = (Get-Date).AddSeconds($Seconds)
  while ((Get-Date) -lt $end) {
    $ok = $false
    try { $ok = & $Test } catch { }
    if ($ok) { Write-Host "ok    $What"; return }
    Start-Sleep -Milliseconds 200
  }
  throw "FAILED: $What (copies running: $(Copies), window: $(Window), first window: $w)"
}
function Window { [W.U]::FindWindow('FLUTTER_RUNNER_WIN32_WINDOW', 'Task Blocks') }
function Copies { @(Get-Process task_blocks -ErrorAction SilentlyContinue).Count }
function Listed { (Get-Content -Raw $feed | ConvertFrom-Json).tasks.id }

Start-Process $Exe
Wait-For 'the list is written' { (Listed).Count -eq 4 } 60
$w = Window

[void][W.U]::ShowWindow($w, 6)
Wait-For 'minimised' { [W.U]::IsIconic($w) }
Start-Process $Exe 'taskblocks://done?id=t-1'
Wait-For 'a ticked task leaves the list' { 't-1' -notin (Listed) }
Wait-For 'one copy after a tick' { (Copies) -eq 1 }
if (-not [W.U]::IsIconic($w)) { throw 'FAILED: the tick brought the window up' }
Write-Host 'ok    the window stayed minimised'

Start-Process $Exe 'taskblocks://open?id=t-2'
Wait-For 'open restores the window' { -not [W.U]::IsIconic($w) }
Wait-For 'one copy after open' { (Copies) -eq 1 }
Write-Host "info  in front after open: $([W.U]::GetForegroundWindow() -eq $w)"

[void][W.U]::ShowWindow($w, 0)
Start-Process $Exe
Wait-For 'a plain start shows a hidden window' { [W.U]::IsWindowVisible($w) }
Wait-For 'one copy after a plain start' { (Copies) -eq 1 }

[void][W.U]::PostMessage($w, 0x10, [IntPtr]::Zero, [IntPtr]::Zero)
Start-Process $Exe
Wait-For 'closing and starting again at once leaves one copy' { (Copies) -eq 1 -and (Window) -ne [IntPtr]::Zero -and (Window) -ne $w }

Start-Sleep 5
[void][W.U]::PostMessage((Window), 0x10, [IntPtr]::Zero, [IntPtr]::Zero)
Wait-For 'closed' { (Copies) -eq 0 }
if (-not (Test-Path $feed)) { throw 'FAILED: the file went when the app closed' }
Start-Process $Exe 'taskblocks://done?id=t-3'
Wait-For 'a tick with the app closed is done' { 't-3' -notin (Listed) } 60
Wait-For 'and it started minimised' { [W.U]::IsIconic((Window)) }
Get-Process task_blocks | Stop-Process
