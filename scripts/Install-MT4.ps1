param(
    [string] $MetaEditorPath = "${env:ProgramFiles(x86)}\xChief MT4\metaeditor.exe",
    [string] $TerminalDataDirectory
)

$ErrorActionPreference = 'Stop'
$projectRoot = Split-Path -Parent $PSScriptRoot
$metaEditor = (Resolve-Path -LiteralPath $MetaEditorPath).Path
$installDirectory = Split-Path -Parent $metaEditor

if (!$TerminalDataDirectory) {
    $terminalRoot = Join-Path $env:APPDATA 'MetaQuotes\Terminal'
    $terminalMatches = @(Get-ChildItem -LiteralPath $terminalRoot -Directory | Where-Object {
        $origin = Join-Path $_.FullName 'origin.txt'
        (Test-Path -LiteralPath $origin -PathType Leaf) -and
            ((Get-Content -LiteralPath $origin -Raw).Trim().TrimEnd('\') -ieq $installDirectory.TrimEnd('\'))
    })
    if ($terminalMatches.Count -ne 1) {
        throw "Found $($terminalMatches.Count) data directories for $installDirectory. Supply -TerminalDataDirectory explicitly."
    }
    $TerminalDataDirectory = $terminalMatches[0].FullName
}

$terminalMql = (Resolve-Path -LiteralPath (Join-Path $TerminalDataDirectory 'MQL4')).Path
$projectMql = Join-Path $projectRoot 'MQL4'
$expertSubfolder = 'Experts\MT4BacktestLab'
$includeSubfolder = 'Include\MT4BacktestLab'
$projectSourceName = 'MT4BacktestLab_Phase1.mq4'
$sourceName = 'backtest lab v1.mq4'
$binaryName = 'backtest lab v1.ex4'
$sourceDir = Join-Path $terminalMql $expertSubfolder
$includeDir = Join-Path $terminalMql $includeSubfolder
$source = Join-Path $sourceDir $sourceName
$destination = Join-Path $sourceDir $binaryName
$legacyDestination = Join-Path $sourceDir 'MT4BacktestLab_Phase1.ex4'

$defines = Join-Path (Join-Path $projectMql $includeSubfolder) 'Defines.mqh'
$versionLine = Select-String -LiteralPath $defines -Pattern '^\s*#define\s+LAB_VERSION\s+"([A-Za-z0-9._-]+)"'
if (!$versionLine) {
    throw 'Could not read LAB_VERSION from Defines.mqh.'
}
$version = $versionLine.Matches[0].Groups[1].Value

$installLock = New-Object System.Threading.Mutex($false, 'Local\MT4BacktestLab.Install')
$ownsLock = $false
try {
    try {
        $ownsLock = $installLock.WaitOne(0)
    }
    catch [System.Threading.AbandonedMutexException] {
        $ownsLock = $true
    }
    if (!$ownsLock) {
        throw 'Another MT4 Backtest Lab installation is in progress.'
    }

    $tradeCsvDirectory = Join-Path $terminalMql 'Files\Backtest'
    New-Item -ItemType Directory -Path $sourceDir, $includeDir, $tradeCsvDirectory -Force | Out-Null
    Copy-Item -LiteralPath (Join-Path (Join-Path $projectMql $expertSubfolder) $projectSourceName) -Destination $source -Force
    Get-ChildItem -LiteralPath (Join-Path $projectMql $includeSubfolder) -Filter '*.mqh' -File |
        Copy-Item -Destination $includeDir -Force

    # Compile the installed source snapshot outside Experts so MetaEditor cannot overwrite the active EX4.
    $buildDir = Join-Path ([IO.Path]::GetTempPath()) ('MT4BacktestLab-build-' + [guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Path $buildDir | Out-Null
    $buildSource = Join-Path $buildDir $sourceName
    $buildBinary = Join-Path $buildDir $binaryName
    $buildLog = Join-Path $buildDir 'MetaEditor.log'
    Copy-Item -LiteralPath $source -Destination $buildSource

    $arguments = '/compile:"{0}" /inc:"{1}" /log:"{2}"' -f $buildSource, $terminalMql, $buildLog
    $process = Start-Process -FilePath $metaEditor -ArgumentList $arguments -WindowStyle Hidden -PassThru
    if (!$process.WaitForExit(60000)) {
        throw "MetaEditor timed out. The installed EX4 was preserved. Build directory: $buildDir"
    }
    if (!(Test-Path -LiteralPath $buildLog -PathType Leaf)) {
        throw "MetaEditor did not produce a log. The installed EX4 was preserved. Build directory: $buildDir"
    }
    $result = Select-String -LiteralPath $buildLog -Pattern '^\s*Result:\s+0 errors,\s+\d+ warnings?,'
    if (!$result -or !(Test-Path -LiteralPath $buildBinary -PathType Leaf) -or (Get-Item -LiteralPath $buildBinary).Length -eq 0) {
        Get-Content -LiteralPath $buildLog
        throw "Compilation failed. The installed EX4 was preserved. Build log: $buildLog"
    }

    $timestamp = Get-Date -Format 'yyyyMMdd-HHmmss-fff'
    $pending = Join-Path $sourceDir ($binaryName + '.' + [guid]::NewGuid().ToString('N') + '.pending')
    Copy-Item -LiteralPath $buildBinary -Destination $pending
    $backup = $null
    $legacyBackup = $null
    try {
        if (Test-Path -LiteralPath $legacyDestination -PathType Leaf) {
            $backupDirectory = Join-Path $projectRoot 'MT4BacktestLab-Backups'
            New-Item -ItemType Directory -Path $backupDirectory -Force | Out-Null
            $legacyBackup = Join-Path $backupDirectory ($timestamp + '-MT4BacktestLab_Phase1.ex4')
            $legacyHash = (Get-FileHash -LiteralPath $legacyDestination).Hash
            Copy-Item -LiteralPath $legacyDestination -Destination $legacyBackup
            if ((Get-FileHash -LiteralPath $legacyBackup).Hash -ne $legacyHash) {
                throw "Legacy backup verification failed. Both installed executables were preserved."
            }
        }
        if (Test-Path -LiteralPath $destination -PathType Leaf) {
            $backupDirectory = Join-Path $projectRoot 'MT4BacktestLab-Backups'
            New-Item -ItemType Directory -Path $backupDirectory -Force | Out-Null
            $backup = Join-Path $backupDirectory ($timestamp + '-' + $binaryName)
            $priorHash = (Get-FileHash -LiteralPath $destination).Hash
            Copy-Item -LiteralPath $destination -Destination $backup
            if ((Get-FileHash -LiteralPath $backup).Hash -ne $priorHash) {
                throw "Backup verification failed. The installed EX4 was preserved. Backup: $backup"
            }
            [IO.File]::Replace($pending, $destination, [NullString]::Value)
        }
        else {
            [IO.File]::Move($pending, $destination)
        }
    }
    finally {
        if (Test-Path -LiteralPath $pending -PathType Leaf) {
            Remove-Item -LiteralPath $pending
        }
    }

    $installedHash = (Get-FileHash -LiteralPath $destination).Hash
    if ($installedHash -ne (Get-FileHash -LiteralPath $buildBinary).Hash) {
        throw "Installed EX4 does not match the compiler output. Backup: $backup"
    }

    if ($legacyBackup) {
        Remove-Item -LiteralPath $legacyDestination
        if (!$backup) { $backup = $legacyBackup }
    }

    [pscustomobject]@{
        Version = $version
        CompileResult = $result.Line.Trim()
        Source = $source
        Includes = $includeDir
        TradeCsvDirectory = $tradeCsvDirectory
        Executable = $destination
        Backup = $backup
        LegacyBackup = $legacyBackup
        BuildLog = $buildLog
        SHA256 = $installedHash
    }
}
finally {
    if ($ownsLock) {
        $installLock.ReleaseMutex()
    }
    $installLock.Dispose()
}
