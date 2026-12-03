# Find Android TVs on your Wi-Fi: scans the local /24 for ADB (5555) and Cast (8008).
# Saves the first TV with ADB open to tools\.tv_host. Windows counterpart of find-tv.sh.
# Usage: tools\find-tv.ps1  [-TimeoutMs 1000]
param([int]$TimeoutMs = 1000)
$ErrorActionPreference = 'Stop'
Set-Location $PSScriptRoot

# IP of the interface that carries the default route (normally Wi-Fi)
$route = Get-NetRoute -DestinationPrefix 0.0.0.0/0 -ErrorAction SilentlyContinue | Sort-Object RouteMetric | Select-Object -First 1
$ip = if ($route) { (Get-NetIPAddress -AddressFamily IPv4 -InterfaceIndex $route.InterfaceIndex | Select-Object -First 1).IPAddress }
if (-not $ip) { Write-Host "Couldn't work out this computer's IP. Are you on Wi-Fi?"; exit 1 }
$net = $ip -replace '\.\d+$', ''
Write-Host "Scanning $net.0/24 from $ip ..."

# Fire all TCP connects at once, then wait once for the timeout
$probes = foreach ($i in 1..254) {
    foreach ($port in 5555, 8008) {
        $c = New-Object System.Net.Sockets.TcpClient
        [pscustomobject]@{ Host = "$net.$i"; Port = $port; Client = $c; Task = $c.ConnectAsync("$net.$i", $port) }
    }
}
try { [void][System.Threading.Tasks.Task]::WaitAll([System.Threading.Tasks.Task[]]$probes.Task, $TimeoutMs) } catch {}
$open = $probes | Where-Object { $_.Task.Status -eq 'RanToCompletion' -and $_.Client.Connected }
$probes | ForEach-Object { $_.Client.Dispose() }

$sortKey = { [int]($_ -split '\.')[3] }
$cast = @($open | Where-Object Port -eq 8008 | ForEach-Object Host | Sort-Object $sortKey)
$adb  = @($open | Where-Object Port -eq 5555 | ForEach-Object Host | Sort-Object $sortKey)

foreach ($h in $cast) {
    $name = $null
    try { $name = (Invoke-RestMethod "http://${h}:8008/setup/eureka_info?params=name" -TimeoutSec 3).name } catch {}
    Write-Host ("Cast device: $h" + $(if ($name) { " ($name)" } else { '' }))
}

if ($adb.Count -gt 0) {
    $first = $adb[0]
    Write-Host "ADB open on: $($adb -join ' ')"
    [IO.File]::WriteAllText((Join-Path $PSScriptRoot '.tv_host'), "$first`n")   # no BOM: tv.py reads it raw
    Write-Host "Saved $first to tools\.tv_host. Next: tools\venv\Scripts\python.exe -I tools\tv.py --probe"
} else {
    Write-Host "No TV with ADB open. On the TV turn on Developer options -> USB debugging, then rerun."
    if ($cast.Count) { Write-Host "(Your TV is probably one of the Cast devices above.)" }
    exit 1
}
