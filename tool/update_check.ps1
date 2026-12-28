# Item 126: tries an update from inside the app on the built installer, for GitHub Actions.
# Installs the app, has a stand-in for GitHub on this machine offer the same installer as 9.9.9,
# lets the app update itself (TASKBLOCKS_UPDATE_TEST=install stands in for the click), and checks
# that the app closes, the installer runs and the app opens again with the same tasks.
# It replaces the app's saved tasks with made-up ones, so it refuses to run anywhere else.
param([Parameter(Mandatory)][string]$Setup)
$ErrorActionPreference = 'Stop'
if ($env:GITHUB_ACTIONS -ne 'true') { throw 'Only for GitHub Actions: this overwrites the saved tasks.' }

$Setup = (Resolve-Path $Setup).Path
$version = ([IO.Path]::GetFileName($Setup) -split '_')[1]
# Installed in a folder of its own choosing, with a space in it: the update must replace that copy.
$folder = Join-Path $env:RUNNER_TEMP 'My Apps\Task Blocks here'
$installed = Join-Path $folder 'task_blocks.exe'
$default = Join-Path $env:LOCALAPPDATA 'Programs\Task Blocks'
$uninstall = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\{6E1B6B4C-5B1A-4C7E-9E5D-3C2B7A0D9F41}_is1'
$data = Join-Path $env:APPDATA 'Task Blocks\task_blocks'
$port = 8765

function Wait-For([string]$What, [scriptblock]$Test, [int]$Seconds = 30) {
  $end = (Get-Date).AddSeconds($Seconds)
  while ((Get-Date) -lt $end) {
    $ok = $false
    try { $ok = & $Test } catch { }
    if ($ok) { Write-Host "ok    $What"; return }
    Start-Sleep -Milliseconds 250
  }
  throw "FAILED: $What"
}
function Running { @(Get-Process task_blocks -ErrorAction SilentlyContinue) }

Get-Process task_blocks -ErrorAction SilentlyContinue | Stop-Process -Force
Start-Sleep 1

# 1. Install by hand, as the first version is.
Remove-Item -Recurse -Force -ErrorAction SilentlyContinue $default
$p = Start-Process $Setup "/VERYSILENT /SUPPRESSMSGBOXES /NORESTART `"/DIR=$folder`"" -Wait -PassThru
if ($p.ExitCode -ne 0) { throw "FAILED: the installer ended with $($p.ExitCode)" }
Wait-For 'installed for this user' { Test-Path $installed }
Wait-For "Windows knows version $version" { (Get-ItemProperty $uninstall).DisplayVersion -eq $version }
# To see that the update's installer ran, it has to put the version back.
Set-ItemProperty $uninstall DisplayVersion '0.0.0-before-update'
$before = (Get-Item $installed).LastWriteTimeUtc
(Get-Item $installed).LastWriteTimeUtc = [datetime]'2000-01-01'

# 2. Made-up tasks.
New-Item -ItemType Directory -Force $data | Out-Null
Remove-Item -Force -ErrorAction SilentlyContinue (Join-Path $data 'updates.json')
$tasks = foreach ($n in 1..3) { @{ id = "u-$n"; title = "Made-up task $n"; notes = ''; createdAt = '2026-01-01T09:00:00.000' } }
@{ active = @($tasks); archived = @() } | ConvertTo-Json -Depth 5 | Set-Content -Encoding utf8NoBOM (Join-Path $data 'tasks.json')

# 3. The stand-in for GitHub: the same installer, offered as 9.9.9.
$site = Join-Path $env:RUNNER_TEMP 'fake-github'
New-Item -ItemType Directory -Force $site | Out-Null
$offered = Join-Path $site 'TaskBlocks_9.9.9_x64-setup.exe'
Copy-Item $Setup $offered
$hash = (Get-FileHash $offered -Algorithm SHA256).Hash.ToLower()
ConvertTo-Json -Depth 5 @(@{
    tag_name = 'v9.9.9'; draft = $false; prerelease = $false; body = 'Made-up version for the test'
    published_at = '2026-12-26T10:00:00Z'
    assets = @(@{ name = 'TaskBlocks_9.9.9_x64-setup.exe'; size = (Get-Item $offered).Length; digest = "sha256:$hash"
        browser_download_url = "http://127.0.0.1:$port/TaskBlocks_9.9.9_x64-setup.exe" })
  }) | Set-Content -Encoding utf8NoBOM (Join-Path $site 'releases')
$server = Start-Process python -ArgumentList '-m', 'http.server', $port, '--bind', '127.0.0.1', '--directory', $site -PassThru -WindowStyle Hidden
Wait-For 'the stand-in answers' { (Invoke-WebRequest "http://127.0.0.1:$port/releases?per_page=50" -UseBasicParsing).StatusCode -eq 200 }

try {
  # 4. Start the installed app pointed at the stand-in; it finds 9.9.9 about 20 seconds in.
  $env:TASKBLOCKS_UPDATE_URL = "http://127.0.0.1:$port"
  $env:TASKBLOCKS_UPDATE_TEST = 'install'
  $first = Start-Process $installed -PassThru
  Remove-Item Env:TASKBLOCKS_UPDATE_URL, Env:TASKBLOCKS_UPDATE_TEST
  Wait-For 'the app runs' { (Running).Count -eq 1 } 30
  Wait-For 'the app saved a backup before updating' { @(Get-ChildItem (Join-Path $data 'backups') -Filter '*-before-9.9.9.json' -ErrorAction SilentlyContinue).Count -eq 1 } 90
  Wait-For 'the app closed by itself' { $first.HasExited } 30
  # 1.20.1: the installer's helper is unpacked in the updates folder next to the app, not Temp.
  $log = Join-Path $folder 'updates\install.log'
  $line = try { Select-String -Path $log -Pattern 'Created (?:protected )?temporary directory: (.*)' | Select-Object -First 1 } catch { $null }
  if ($line) {
    $tmpDir = $line.Matches[0].Groups[1].Value
    if ($tmpDir -notlike "$folder\updates\tmp\*") { throw "FAILED: the installer unpacked into $tmpDir" }
    Write-Host "ok    the installer unpacked into the updates folder ($tmpDir)"
  } else {
    Write-Host 'info  the install log was gone before it could be read'
  }
  Wait-For 'the installer ran' { (Get-ItemProperty $uninstall).DisplayVersion -eq $version } 90
  Wait-For 'the app opened again by itself' { @(Running | Where-Object Id -ne $first.Id).Count -eq 1 } 60
  if ((Get-Item $installed).LastWriteTimeUtc -ne $before) { throw 'FAILED: the copy that ran was not replaced' }
  Write-Host 'ok    the copy that ran was replaced, in its own folder'
  if (-not (Test-Path (Join-Path $folder 'data\flutter_assets'))) { throw 'FAILED: the data folder is missing after the update' }
  Write-Host 'ok    the data folder is there'
  if (Test-Path $default) { throw "FAILED: a second copy went to $default" }
  if ((Running | Select-Object -First 1).Path -ne $installed) { throw 'FAILED: the app that opened again is another copy' }
  Write-Host 'ok    no second copy, and the same copy opened again'
  $tasksNow = (Get-Content -Raw (Join-Path $data 'tasks.json') | ConvertFrom-Json).active.id -join ' '
  if ($tasksNow -ne 'u-1 u-2 u-3') { throw "FAILED: the tasks after the update are '$tasksNow'" }
  Write-Host 'ok    the same tasks after the update'
  Wait-For 'the updates folder is emptied on the new start' { -not (Test-Path (Join-Path $folder 'updates\*')) } 30
  if (Test-Path (Join-Path $data 'updates')) { throw 'FAILED: an updates folder was made with the tasks' }
  Write-Host 'ok    nothing of the update went with the tasks'
} finally {
  # The app that opened again still has the stand-in's address: stop it before it updates again.
  Get-Process task_blocks -ErrorAction SilentlyContinue | Stop-Process -Force
  Stop-Process -Id $server.Id -Force -ErrorAction SilentlyContinue
}
Write-Host 'All update checks passed.'
