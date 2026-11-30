# Source this script in PowerShell before running flutter/dart/gradle commands
# Example: . F:\piliplus\tool\env_f_cache.ps1
$ProjectRoot = Split-Path -Parent $PSScriptRoot
$CacheRoot = Join-Path $ProjectRoot ".cache"

$dirs = @(
    "pub_cache",
    "tmp",
    "gradle",
    "agent_video"
)

foreach ($d in $dirs) {
    $full = Join-Path $CacheRoot $d
    if (-not (Test-Path $full)) {
        New-Item -ItemType Directory -Path $full -Force | Out-Null
    }
}

$env:PUB_CACHE = Join-Path $CacheRoot "pub_cache"
$env:PUB_HOSTED_URL = "https://pub.flutter-io.cn"
$env:TEMP = Join-Path $CacheRoot "tmp"
$env:TMP = Join-Path $CacheRoot "tmp"
$env:GRADLE_USER_HOME = Join-Path $CacheRoot "gradle"

Write-Host "[PiliPlus Cache] PUB_CACHE=$env:PUB_CACHE (PUB_HOSTED_URL=$env:PUB_HOSTED_URL)"
Write-Host "[PiliPlus Cache] TEMP=$env:TEMP"
Write-Host "[PiliPlus Cache] GRADLE_USER_HOME=$env:GRADLE_USER_HOME"
