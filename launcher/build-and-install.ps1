# Build the launcher APK with the bare SDK tools (no Gradle) and install it on the TV as the home screen.
# Windows counterpart of build-and-install.sh. Needs .\setup.ps1 (JDK 17 + Android SDK) first.
#   launcher\build-and-install.ps1           build + install
#   launcher\build-and-install.ps1 -Build    build only
#   -MinSdk 30 -StockLauncher com.google.android.apps.tv.launcherx   for Google TV (the .sh defaults)
# Defaults here are for Android 9 Android TV (Sony BRAVIA): min SDK 28, stock launcher com.google.android.tvlauncher.
param([switch]$Build, [int]$MinSdk = 28, [string]$StockLauncher = 'com.google.android.tvlauncher')
$ErrorActionPreference = 'Stop'
$OutputEncoding = New-Object System.Text.UTF8Encoding $false   # no BOM when piping to tv.py
Set-Location $PSScriptRoot

function Invoke-Native([string]$exe, [string[]]$argv) {
    & $exe @argv
    if ($LASTEXITCODE -ne 0) { throw "$(Split-Path -Leaf $exe) failed (exit $LASTEXITCODE)" }
}

if (-not $env:JAVA_HOME) {
    $javac = Get-Command javac -ErrorAction SilentlyContinue
    if (-not $javac) { throw "JDK 17 not found. Run .\setup.ps1 first." }
    $env:JAVA_HOME = Split-Path (Split-Path $javac.Source)
}
$env:PATH = "$env:JAVA_HOME\bin;$env:PATH"
$SDK = if ($env:ANDROID_HOME) { $env:ANDROID_HOME } else { Join-Path $env:LOCALAPPDATA 'Android\Sdk' }
$BT = Join-Path $SDK 'build-tools\34.0.0'
$JAR = Join-Path $SDK 'platforms\android-34\android.jar'
if (-not (Test-Path $JAR)) { throw "Android SDK not found at $SDK. Run .\setup.ps1 first." }
$STOCK = $StockLauncher
$B = 'build'

Remove-Item -Recurse -Force $B -ErrorAction SilentlyContinue
New-Item -ItemType Directory -Force "$B\gen", "$B\classes", "$B\dex" | Out-Null
Invoke-Native "$BT\aapt2.exe" @('compile', '--dir', 'res', '-o', "$B\res.zip")
# Optional private overrides (git-ignored), e.g. private\values\calendar.xml.
$overlay = @()
if (Test-Path private) {
    Invoke-Native "$BT\aapt2.exe" @('compile', '--dir', 'private', '-o', "$B\private.zip")
    $overlay = @('-R', "$B\private.zip")
}
Invoke-Native "$BT\aapt2.exe" (@('link', '-o', "$B\base.apk", '-I', $JAR, '--manifest', 'AndroidManifest.xml',
    '--java', "$B\gen", '-A', 'assets', '--min-sdk-version', "$MinSdk", '--target-sdk-version', '30', "$B\res.zip") + $overlay)
$java = @(Get-ChildItem -Recurse -Filter *.java src, "$B\gen" | ForEach-Object FullName)
Invoke-Native javac (@('-encoding', 'UTF-8', '-nowarn', '-Xlint:-options', '--release', '11', '-classpath', $JAR, '-d', "$B\classes") + $java)
$classes = @(Get-ChildItem -Recurse -Filter *.class "$B\classes" | ForEach-Object FullName)
Invoke-Native "$BT\d8.bat" (@('--min-api', "$MinSdk", '--lib', $JAR, '--output', "$B\dex") + $classes)

Copy-Item "$B\base.apk" "$B\unsigned.apk"
# Append classes.dex without rewriting the existing entries (like `zip -u`). Python's zipfile in append mode
# leaves aapt2's entries byte-for-byte; .NET's ZipArchive 'Update' rewrites the whole archive.
Invoke-Native ..\tools\venv\Scripts\python.exe @('-I', '-c',
    'import sys, zipfile; z = zipfile.ZipFile(sys.argv[1], ''a'', zipfile.ZIP_DEFLATED); z.write(sys.argv[2], ''classes.dex''); z.close()',
    "$B\unsigned.apk", "$B\dex\classes.dex")

Invoke-Native "$BT\zipalign.exe" @('-f', '4', "$B\unsigned.apk", "$B\aligned.apk")
if (-not (Test-Path debug.keystore)) {
    Invoke-Native keytool @('-genkeypair', '-keystore', 'debug.keystore', '-storepass', 'android', '-keypass', 'android',
        '-alias', 'tvhome', '-keyalg', 'RSA', '-keysize', '2048', '-validity', '10000', '-dname', 'CN=tvhome')
}
Invoke-Native "$BT\apksigner.bat" @('sign', '--ks', 'debug.keystore', '--ks-pass', 'pass:android', '--out', "$B\tvhome.apk", "$B\aligned.apk")
Write-Host "built $B\tvhome.apk ($((Get-Item "$B\tvhome.apk").Length) bytes)"
if ($Build) { exit 0 }

$PY = '..\tools\venv\Scripts\python.exe'
Invoke-Native $PY @('-I', '..\tools\tv.py', '--push-b64', "$B\tvhome.apk", '/data/local/tmp/tvhome.apk')
@(
    'pm install -r /data/local/tmp/tvhome.apk'
    'rm -f /data/local/tmp/tvhome.apk'
    'pm grant com.mihir.tvhome android.permission.ACCESS_FINE_LOCATION'
    'pm grant com.mihir.tvhome android.permission.READ_CALENDAR'
    'cmd package set-home-activity --user 0 com.mihir.tvhome/.MainActivity'
    "pm disable-user --user 0 $STOCK"
    'pm disable-user --user 0 com.google.android.tungsten.setupwraith'
    'cmd package set-home-activity --user 0 com.mihir.tvhome/.MainActivity'
    'am force-stop com.android.tv.settings'
    'input keyevent KEYCODE_HOME'
) | & $PY -I ..\tools\tv.py --batch
if ($LASTEXITCODE -ne 0) { throw "tv.py failed (exit $LASTEXITCODE)" }
Write-Host "Installed. Press Home on the remote."
