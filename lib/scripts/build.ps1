param(
    [string]$Arg = ''
)

try {
    $versionName = $null

    $versionCode = [int](git rev-list --count HEAD).Trim()

    $commitHash = (git rev-parse HEAD).Trim()

    # Detect release version from tag if available (e.g. v2.1.4.1 or release-2.1.4.1)
    $tagVersion = $null
    $ancestorTagVersion = $null
    $targetTag = if ($env:tag) { $env:tag } elseif ($env:GITHUB_REF_NAME) { $env:GITHUB_REF_NAME } else { $null }
    if ($targetTag -and ($targetTag -match 'v?(\d+\.\d+\.\d+(\.\d+)?)')) {
        $tagVersion = $matches[1]
    }
    if (-not $tagVersion) {
        $exactTag = (git describe --tags --exact-match HEAD 2>$null)
        if ($LASTEXITCODE -eq 0 -and $exactTag) {
            $exactStr = ($exactTag | Out-String).Trim()
            if ($exactStr -match 'v?(\d+\.\d+\.\d+(\.\d+)?)') {
                $tagVersion = $matches[1]
            }
        }
    }
    if (-not $tagVersion) {
        $ancestorTag = (git describe --tags --abbrev=0 HEAD 2>$null)
        if ($LASTEXITCODE -eq 0 -and $ancestorTag) {
            $ancestorStr = ($ancestorTag | Out-String).Trim()
            if ($ancestorStr -match 'v?(\d+\.\d+\.\d+\.\d+)') {
                $ancestorTagVersion = $matches[1]
            }
        }
    }

    $updatedContent = foreach ($line in (Get-Content -Path 'pubspec.yaml' -Encoding UTF8)) {
        if ($line -match '^\s*version:\s*([^\+\s]+)') {
            $rawPubVersion = $matches[1]
            if ($rawPubVersion -match '^(\d+\.\d+\.\d+)') {
                $semverPubVersion = $matches[1]
            } else {
                $semverPubVersion = $rawPubVersion
            }
            $baseVersionName = if ($tagVersion) {
                $tagVersion
            } elseif ($ancestorTagVersion -and $ancestorTagVersion.StartsWith("$semverPubVersion.")) {
                $ancestorTagVersion
            } else {
                $semverPubVersion
            }
            $versionName = $baseVersionName
            if ($Arg -eq 'android') {
                $versionName += '-' + $commitHash.Substring(0, 9)
            }
            # pubspec.yaml MUST remain valid 3-part SemVer (X.Y.Z+build)
            # otherwise Flutter build/pub tools fail with 'Invalid version number'
            "version: $semverPubVersion+$versionCode"
        }
        else {
            $line
        }
    }

    if ($null -eq $versionName) {
        throw 'version not found'
    }

    $pubspecPath = (Resolve-Path 'pubspec.yaml').Path
    [System.IO.File]::WriteAllLines($pubspecPath, [string[]]$updatedContent, [System.Text.UTF8Encoding]::new($false))

    $buildTime = [int]([DateTimeOffset]::Now.ToUnixTimeSeconds())

    $data = @{
        'pili.name' = $versionName
        'pili.code' = $versionCode
        'pili.hash' = $commitHash
        'pili.time' = $buildTime
    }

    $data | ConvertTo-Json -Compress | Out-File 'pili_release.json' -Encoding UTF8

    if ($env:GITHUB_ENV) {
        Add-Content -Path $env:GITHUB_ENV -Value "version=$versionName+$versionCode"
        Add-Content -Path $env:GITHUB_ENV -Value "build_name=$baseVersionName"
        Add-Content -Path $env:GITHUB_ENV -Value "build_number=$versionCode"
    }
}
catch {
    Write-Error "Prebuild Error: $($_.Exception.Message)"
    exit 1
}