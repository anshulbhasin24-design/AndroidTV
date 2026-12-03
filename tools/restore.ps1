# Undo everything: re-enable every package in the debloat list, bring back the stock launcher (and
# Google TV's setup app) and make the stock launcher the default home again.
# Windows counterpart of restore.sh.
# Usage: tools\restore.ps1 <debloat list>
#   $env:STOCK_LAUNCHER='com.google.android.tvlauncher/.MainActivity'; tools\restore.ps1 list.txt   (older Android TV)
param([Parameter(Mandatory = $true)][string]$List)
$ErrorActionPreference = 'Stop'
$OutputEncoding = New-Object System.Text.UTF8Encoding $false   # no BOM when piping to tv.py
$List = (Resolve-Path $List).Path
Set-Location (Split-Path $PSScriptRoot)
$PY = if ($env:PY) { $env:PY } else { 'tools\venv\Scripts\python.exe' }
$STOCK = if ($env:STOCK_LAUNCHER) { $env:STOCK_LAUNCHER } else { 'com.google.android.apps.tv.launcherx/.home.HomeActivity' }

$cmds = @(Get-Content $List | Where-Object { $_ -notmatch '^\s*(#|$)' } | ForEach-Object { 'pm enable ' + ($_.Trim() -split '\s+')[0] })
$cmds += 'pm enable com.google.android.tungsten.setupwraith'
$cmds += 'pm enable ' + ($STOCK -split '/')[0]
$cmds += "cmd package set-home-activity --user 0 $STOCK"
$cmds += 'input keyevent KEYCODE_HOME'
$cmds | & $PY -I tools\tv.py --batch
if ($LASTEXITCODE -ne 0) { throw "tv.py failed (exit $LASTEXITCODE)" }
Write-Host "Restored. Press Home on the remote."
