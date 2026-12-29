#requires -Version 5.1
# Windows-only regression test for the 0.4 installer failure:
# process lookup must match the install directory, not a sibling with the same prefix,
# and only processes loaded from that directory are ended.
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
. (Join-Path $root 'lib\windows-processes.ps1')

$work = Join-Path $env:TEMP ('dsh-updater-process-test-' + [guid]::NewGuid().ToString('N'))
$install = Join-Path $work 'DeepSeekHarness'
$sibling = Join-Path $work 'DeepSeekHarness-old'
$pin = Join-Path $env:SystemRoot 'System32\ping.exe'
$spawned = @()
$passed = 0

function Assert-True([bool]$Condition, [string]$Name) {
    if (-not $Condition) { throw "not ok - $Name" }
    $script:passed++
    Write-Host "ok - $Name"
}

try {
    New-Item -ItemType Directory -Force -Path $install, $sibling | Out-Null
    Copy-Item -LiteralPath $pin -Destination (Join-Path $install 'helper.exe')
    Copy-Item -LiteralPath $pin -Destination (Join-Path $sibling 'helper.exe')

    # The CUA shared helper runs with its own directory as the working directory.
    $inside = Start-Process -FilePath (Join-Path $install 'helper.exe') -ArgumentList '-n', '120', '127.0.0.1' -WorkingDirectory $install -WindowStyle Hidden -PassThru
    $spawned += $inside
    $outside = Start-Process -FilePath (Join-Path $sibling 'helper.exe') -ArgumentList '-n', '120', '127.0.0.1' -WorkingDirectory $sibling -WindowStyle Hidden -PassThru
    $spawned += $outside
    Start-Sleep -Milliseconds 500

    $found = @(Get-InstallDirProcesses -InstallDir $install -ExcludePid $PID)
    Assert-True ($found.Count -eq 1 -and $found[0].ProcessId -eq $inside.Id) 'finds the process loaded from the install directory'
    Assert-True (@($found | Where-Object { $_.ProcessId -eq $outside.Id }).Count -eq 0) 'does not match a sibling directory sharing the name prefix'

    $withSlash = @(Get-InstallDirProcesses -InstallDir ($install + '\') -ExcludePid $PID)
    Assert-True ($withSlash.Count -eq 1 -and $withSlash[0].ProcessId -eq $inside.Id) 'accepts an install directory with a trailing slash'

    $renameBlocked = $false
    try { [System.IO.Directory]::Move($install, $install + '-blocked') } catch { $renameBlocked = $true }
    Assert-True $renameBlocked 'an active helper blocks the directory rename (the installer error 5)'

    $sweepLog = { param($Message) Write-Host "  sweep: $Message" }
    $clean = Stop-InstallDirProcesses -InstallDir $install -GraceSeconds 0.2 -TimeoutSeconds 10 -ExcludePid $PID -Log $sweepLog
    Assert-True $clean 'reports the install directory clean after the sweep'
    Assert-True $inside.HasExited 'ends the process loaded from the install directory'
    Assert-True (-not $outside.HasExited) 'leaves the process in the sibling directory running'
    Assert-True (@(Get-InstallDirProcesses -InstallDir $install -ExcludePid $PID).Count -eq 0) 'finds no process left in the install directory'

    $renamed = $install + '-renamed'
    [System.IO.Directory]::Move($install, $renamed)
    [System.IO.Directory]::Move($renamed, $install)
    Assert-True $true 'the install directory can be renamed after the sweep'

    $cleanEmpty = Stop-InstallDirProcesses -InstallDir $install -GraceSeconds 0.1 -TimeoutSeconds 2 -ExcludePid $PID
    Assert-True $cleanEmpty 'returns true immediately when nothing is left'
} finally {
    foreach ($p in $spawned) {
        if ($p -and -not $p.HasExited) { try { Stop-Process -Id $p.Id -Force -ErrorAction SilentlyContinue } catch { } }
    }
    if (Test-Path -LiteralPath $work) { Remove-Item -LiteralPath $work -Recurse -Force -ErrorAction SilentlyContinue }
}

Write-Host "windows-processes: $passed cases passed"
