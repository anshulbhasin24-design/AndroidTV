# One-time setup on Windows: Python ADB client, and (unless -NoLauncher) JDK 17 + the Android SDK
# pieces the launcher build needs. Windows counterpart of setup.sh.
#   .\setup.ps1               everything
#   .\setup.ps1 -NoLauncher   just the Python ADB client (enough to find / probe / debloat the TV)
param([switch]$NoLauncher)
$ErrorActionPreference = 'Stop'
Set-Location $PSScriptRoot

function Invoke-Native([string]$exe, [string[]]$argv) {
    & $exe @argv
    if ($LASTEXITCODE -ne 0) { throw "$exe failed (exit $LASTEXITCODE)" }
}

if (-not (Test-Path tools\venv\Scripts\python.exe)) { Invoke-Native python @('-m', 'venv', 'tools\venv') }
Invoke-Native tools\venv\Scripts\python.exe @('-m', 'pip', 'install', '-q', '--no-cache-dir', '-r', 'tools\requirements.txt')
Write-Host "OK  Python ADB client in tools\venv"

if ($NoLauncher) { exit 0 }

# JDK 17 (javac + keytool) via winget
if (-not (Get-Command javac -ErrorAction SilentlyContinue)) {
    if (-not (Get-Command winget -ErrorAction SilentlyContinue)) { throw "Install JDK 17 (e.g. Microsoft Build of OpenJDK 17) and rerun." }
    Invoke-Native winget @('install', '-e', '--id', 'Microsoft.OpenJDK.17', '--accept-source-agreements', '--accept-package-agreements')
    $jdk = Get-ChildItem "$env:ProgramFiles\Microsoft" -Directory -Filter 'jdk-17*' -ErrorAction SilentlyContinue | Sort-Object Name | Select-Object -Last 1
    if (-not $jdk) { Write-Host "JDK installed. Open a NEW PowerShell window and rerun .\setup.ps1"; exit 0 }
    $env:JAVA_HOME = $jdk.FullName; $env:PATH = "$($jdk.FullName)\bin;$env:PATH"   # this session only; winget set it permanently
}
if (-not $env:JAVA_HOME) { $env:JAVA_HOME = Split-Path (Split-Path (Get-Command javac).Source) }

# Android command-line tools
$SDK = if ($env:ANDROID_HOME) { $env:ANDROID_HOME } else { Join-Path $env:LOCALAPPDATA 'Android\Sdk' }
$sdkmanager = Join-Path $SDK 'cmdline-tools\latest\bin\sdkmanager.bat'
if (-not (Test-Path $sdkmanager)) {
    $zipUrl = 'https://dl.google.com/android/repository/commandlinetools-win-11076708_latest.zip'
    $tmp = Join-Path $env:TEMP 'android-cmdline-tools'
    Remove-Item -Recurse -Force $tmp -ErrorAction SilentlyContinue
    New-Item -ItemType Directory -Force $tmp | Out-Null
    Invoke-WebRequest $zipUrl -OutFile "$tmp\clt.zip" -UseBasicParsing
    Expand-Archive "$tmp\clt.zip" -DestinationPath $tmp
    New-Item -ItemType Directory -Force (Join-Path $SDK 'cmdline-tools') | Out-Null
    Move-Item "$tmp\cmdline-tools" (Join-Path $SDK 'cmdline-tools\latest')
}
# Installing the SDK packages means accepting Google's Android SDK licence.
# PowerShell pipes don't reach sdkmanager's prompt reliably, so feed the answers through cmd from a file.
$yes = Join-Path $env:TEMP 'sdk-licences-yes.txt'
[IO.File]::WriteAllText($yes, ("y`r`n" * 20))
cmd /c "`"$sdkmanager`" --sdk_root=`"$SDK`" --licenses < `"$yes`"" | Out-Null
Remove-Item $yes -ErrorAction SilentlyContinue
cmd /c "`"$sdkmanager`" --sdk_root=`"$SDK`" platforms;android-34 build-tools;34.0.0" | Out-Null
# sdkmanager.bat's exit code isn't trustworthy; check the files instead.
foreach ($p in 'platforms\android-34\android.jar', 'build-tools\34.0.0\aapt2.exe') {
    if (-not (Test-Path (Join-Path $SDK $p))) { throw "Android SDK install incomplete: $p missing (licence not accepted or download failed)" }
}
[Environment]::SetEnvironmentVariable('ANDROID_HOME', $SDK, 'User')
Write-Host "OK  JDK 17 + Android SDK (platform 34, build-tools 34.0.0) in $SDK"
