# Read-only snapshot of the TV's state before changing anything (no .sh original; new for Windows).
# Writes backup\<timestamp>\: device props, all/enabled/disabled/third-party package lists, current HOME
# activity and a screenshot. Nothing on the TV is modified.
# Usage: tools\backup.ps1
$ErrorActionPreference = 'Stop'
$OutputEncoding = New-Object System.Text.UTF8Encoding $false   # no BOM when piping to tv.py
Set-Location (Split-Path $PSScriptRoot)
$PY = if ($env:PY) { $env:PY } else { 'tools\venv\Scripts\python.exe' }
$dir = Join-Path 'backup' (Get-Date -Format 'yyyyMMdd-HHmmss')
New-Item -ItemType Directory -Force $dir | Out-Null

$snap = [ordered]@{
    'getprop.txt'           = 'getprop'
    'packages-all.txt'      = 'pm list packages -f -u'
    'packages-enabled.txt'  = 'pm list packages -e'
    'packages-disabled.txt' = 'pm list packages -d'
    'packages-3rdparty.txt' = 'pm list packages -3'
    'home-activity.txt'     = 'cmd package resolve-activity --brief -a android.intent.action.MAIN -c android.intent.category.HOME'
    'home-candidates.txt'   = 'cmd package query-activities --brief -a android.intent.action.MAIN -c android.intent.category.HOME'
}
foreach ($f in $snap.Keys) {
    $out = & $PY -I tools\tv.py $snap[$f]
    if ($LASTEXITCODE -ne 0) { throw "tv.py failed on '$($snap[$f])'" }
    [IO.File]::WriteAllLines((Join-Path (Resolve-Path $dir) $f), [string[]]$out)
    Write-Host "  $f ($(@($out).Count) lines)"
}
& $PY -I tools\tv.py --shot (Join-Path $dir 'before.png') | Out-Null
Write-Host "Backup saved to $dir"
