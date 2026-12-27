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
$env:TMPDIR = $env:TEMP
$env:XDG_CACHE_HOME = $CacheRoot
$env:FLUTTER_SUPPRESS_ANALYTICS = 'true'
$env:DART_SUPPRESS_ANALYTICS = 'true'
$env:DART_TOOL_DIR = Join-Path $CacheRoot 'dart-tool'
$env:LOCALAPPDATA = Join-Path $CacheRoot 'local'
$env:APPDATA = Join-Path $CacheRoot 'roaming'
New-Item -ItemType Directory -Force -Path $env:LOCALAPPDATA,$env:APPDATA | Out-Null
$env:NUGET_PACKAGES = Join-Path $CacheRoot 'nuget/packages'
$env:NUGET_HTTP_CACHE_PATH = Join-Path $CacheRoot 'nuget/http'
$env:NUGET_PLUGINS_CACHE_PATH = Join-Path $CacheRoot 'nuget/plugins'
$env:NUGET_SCRATCH = Join-Path $CacheRoot 'nuget/tmp'
$env:npm_config_cache = Join-Path $CacheRoot 'npm'
$env:PIP_CACHE_DIR = Join-Path $CacheRoot 'pip'
$env:UV_CACHE_DIR = Join-Path $CacheRoot 'uv'
$env:ANDROID_USER_HOME = Join-Path $CacheRoot 'android'
$env:KONAN_DATA_DIR = Join-Path $CacheRoot 'konan'
$env:DOTNET_CLI_HOME = Join-Path $CacheRoot 'dotnet'
$env:GRADLE_USER_HOME = Join-Path $CacheRoot "gradle"

Write-Host "[PiliPlus Cache] PUB_CACHE=$env:PUB_CACHE (PUB_HOSTED_URL=$env:PUB_HOSTED_URL)"
Write-Host "[PiliPlus Cache] TEMP=$env:TEMP"
Write-Host "[PiliPlus Cache] GRADLE_USER_HOME=$env:GRADLE_USER_HOME"
