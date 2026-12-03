# Disable every package in a debloat list (one pm call per shell command; chained pm calls can stop early).
# Packages are disabled for user 0, never uninstalled. Undo with tools\restore.ps1 <same list>.
# Windows counterpart of disable.sh.
# Usage: tools\disable.ps1 examples\tcl-google-tv-g07\debloat.txt
param([Parameter(Mandatory = $true)][string]$List)
$ErrorActionPreference = 'Stop'
$OutputEncoding = New-Object System.Text.UTF8Encoding $false   # no BOM when piping to tv.py
$List = (Resolve-Path $List).Path
Set-Location (Split-Path $PSScriptRoot)
$PY = if ($env:PY) { $env:PY } else { 'tools\venv\Scripts\python.exe' }

$pkgs = Get-Content $List | Where-Object { $_ -notmatch '^\s*(#|$)' } | ForEach-Object { ($_.Trim() -split '\s+')[0] }
$pkgs | ForEach-Object { "pm disable-user --user 0 $_" } | & $PY -I tools\tv.py --batch
if ($LASTEXITCODE -ne 0) { throw "tv.py failed (exit $LASTEXITCODE)" }
