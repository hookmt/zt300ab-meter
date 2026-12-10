[CmdletBinding()]
param([ValidateSet('all','windows','android')][string]$Target = 'all')
$ErrorActionPreference = 'Stop'
$source = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..')).ProviderPath
$tempRoot = [System.IO.Path]::GetFullPath([System.IO.Path]::GetTempPath())
$build = Join-Path $tempRoot ('zt300ab-meter-build-' + [guid]::NewGuid().ToString('N'))
$dist = Join-Path $source 'dist'
$localFlutter = Join-Path $env:LOCALAPPDATA 'FlutterSDK\bin'
if (Test-Path -LiteralPath $localFlutter) { $env:PATH = "$localFlutter;$env:PATH" }
$localJbr = 'C:\Program Files\Android\Android Studio\jbr'
if (-not $env:JAVA_HOME -and (Test-Path -LiteralPath $localJbr)) { $env:JAVA_HOME = $localJbr; $env:PATH = "$localJbr\bin;$env:PATH" }
$localAndroidSdk = Join-Path $env:LOCALAPPDATA 'Android\Sdk'
$projectAndroidSdk = Join-Path $source 'tools\android-sdk'
if ($Target -in @('all','android')) {
    if (Test-Path -LiteralPath $localAndroidSdk) { $env:ANDROID_HOME = $localAndroidSdk; $env:ANDROID_SDK_ROOT = $localAndroidSdk }
    elseif (Test-Path -LiteralPath $projectAndroidSdk) { $env:ANDROID_HOME = $projectAndroidSdk; $env:ANDROID_SDK_ROOT = $projectAndroidSdk }
}
if (-not [System.IO.Path]::GetFullPath($build).StartsWith($tempRoot, [System.StringComparison]::OrdinalIgnoreCase)) { throw 'Invalid temporary build path' }
try {
    New-Item -ItemType Directory -Path $build -ErrorAction Stop | Out-Null
    $excludeDirs = @('tools','dist','build','.dart_tool','.git','.idea','.gradle','ephemeral')
    $excludeFiles = @('.flutter-plugins-dependencies','local.properties','*.iml')
    & robocopy $source $build /E /XD $excludeDirs /XF $excludeFiles /R:1 /W:1 /NFL /NDL /NJH /NJS /NP
    if ($LASTEXITCODE -ge 8) { throw "Copy failed: robocopy exit $LASTEXITCODE" }
    Push-Location $build
    try {
        $ErrorActionPreference = 'Continue'
        & flutter pub get
        $ErrorActionPreference = 'Stop'
        if ($LASTEXITCODE -ne 0) { throw 'flutter pub get failed' }
        if ($Target -in @('all','windows')) {
            $ErrorActionPreference = 'Continue'
            & flutter build windows --release
            $ErrorActionPreference = 'Stop'
            if ($LASTEXITCODE -ne 0) { throw 'Windows build failed' }
        }
        if ($Target -in @('all','android')) {
            $ErrorActionPreference = 'Continue'
            & flutter build apk --release
            $ErrorActionPreference = 'Stop'
            if ($LASTEXITCODE -ne 0) { throw 'Android build failed' }
        }
        New-Item -ItemType Directory -Force -Path $dist | Out-Null
        if ($Target -in @('all','windows')) {
            $zip = Join-Path $build 'zt300ab-meter-windows-portable.zip'
            Compress-Archive -Path (Join-Path $build 'build\windows\x64\runner\Release\*') -DestinationPath $zip
            Copy-Item -LiteralPath $zip -Destination $dist -Force
        }
        if ($Target -in @('all','android')) {
            Copy-Item -LiteralPath (Join-Path $build 'build\app\outputs\flutter-apk\app-release.apk') -Destination (Join-Path $dist 'zt300ab-meter-android.apk') -Force
        }
    } finally { Pop-Location }
} finally {
    if (Test-Path -LiteralPath $build) {
        $resolved = (Resolve-Path -LiteralPath $build).Path
        if (-not $resolved.StartsWith($tempRoot, [System.StringComparison]::OrdinalIgnoreCase) -or -not ([IO.Path]::GetFileName($resolved) -match '^zt300ab-meter-build-[0-9a-f]{32}$')) { throw 'Refusing to remove unexpected path' }
        Remove-Item -LiteralPath $resolved -Recurse -Force
    }
}


