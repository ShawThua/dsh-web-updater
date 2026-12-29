#requires -Version 5.1
# Windows-only regression test for the 0.4 installer failure:
# process lookup must match the install directory, not a sibling with the same prefix,
# and only processes loaded from that directory are ended. Also covers the named
# maintenance lock that keeps cooperating local helpers out of an install.
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
. (Join-Path $root 'lib\windows-processes.ps1')
. (Join-Path $root 'lib\maintenance-lock.ps1')

$work = Join-Path $env:TEMP ('dsh-updater-process-test-' + [guid]::NewGuid().ToString('N'))
$install = Join-Path $work 'DeepSeekHarness'
$sibling = Join-Path $work 'DeepSeekHarness-old'
$pin = Join-Path $env:SystemRoot 'System32\ping.exe'
$spawned = @()
$passed = 0
$lease = $null
$recovered = $null
$holder = $null
$observer = $null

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

    # The maintenance lock is a named mutex shared by contract with cooperating
    # launchers/watchdogs. It must exclude a second updater and survive a crash.
    $lockName = 'Local\DshUpdaterTest-' + [guid]::NewGuid().ToString('N')
    $lease = Enter-DshUpdaterMaintenance -Name $lockName -TimeoutMilliseconds 0
    Assert-True ($null -ne $lease) 'acquires the installation maintenance lock'
    $modulePath = Join-Path $root 'lib\maintenance-lock.ps1'
    $contenderScript = Join-Path $work 'contend-lock.ps1'
    $contenderSource = @'
. '__MODULE__'
$m = Enter-DshUpdaterMaintenance -Name '__NAME__' -TimeoutMilliseconds 100
if ($null -eq $m) { exit 5 }
Exit-DshUpdaterMaintenance $m
exit 6
'@.Replace('__MODULE__', $modulePath).Replace('__NAME__', $lockName)
    Set-Content -LiteralPath $contenderScript -Value $contenderSource -Encoding ASCII
    $contender = Start-Process -FilePath 'powershell.exe' -ArgumentList "-NoProfile -ExecutionPolicy Bypass -File `"$contenderScript`"" -WindowStyle Hidden -PassThru -Wait
    Assert-True ($contender.ExitCode -eq 5) 'a second updater process cannot enter while the lock is held'
    Exit-DshUpdaterMaintenance $lease
    $lease = Enter-DshUpdaterMaintenance -Name $lockName -TimeoutMilliseconds 500
    Assert-True ($null -ne $lease) 'releasing the maintenance lock lets the next updater enter'
    Exit-DshUpdaterMaintenance $lease
    $lease = $null

    $holderScript = Join-Path $work 'hold-lock.ps1'
    $ready = Join-Path $work 'lock-ready.txt'
    $holderSource = @'
. '__MODULE__'
$m = Enter-DshUpdaterMaintenance -Name '__NAME__' -TimeoutMilliseconds 0
if ($null -eq $m) { exit 3 }
[IO.File]::WriteAllText('__READY__', 'ready')
Start-Sleep -Seconds 60
'@.Replace('__MODULE__', $modulePath).Replace('__NAME__', $lockName).Replace('__READY__', $ready)
    Set-Content -LiteralPath $holderScript -Value $holderSource -Encoding ASCII
    $holder = Start-Process -FilePath 'powershell.exe' -ArgumentList "-NoProfile -ExecutionPolicy Bypass -File `"$holderScript`"" -WindowStyle Hidden -PassThru
    $readyDeadline = (Get-Date).AddSeconds(15)
    while (-not (Test-Path -LiteralPath $ready) -and (Get-Date) -lt $readyDeadline) { Start-Sleep -Milliseconds 100 }
    if (-not (Test-Path -LiteralPath $ready)) { throw 'lock holder did not start' }
    # Keep a waiter-side handle open so Windows marks the mutex abandoned when
    # the owner is killed, rather than destroying the kernel object outright.
    $observer = [System.Threading.Mutex]::new($false, $lockName)
    try { Stop-Process -Id $holder.Id -Force -ErrorAction Stop } catch { }
    if (-not $holder.WaitForExit(5000)) { throw 'lock holder did not exit after being ended' }
    $recovered = Enter-DshUpdaterMaintenance -Name $lockName -TimeoutMilliseconds 1500
    Assert-True ($null -ne $recovered) 'recovers the maintenance lock after its owner is killed'
    Exit-DshUpdaterMaintenance $recovered
    $recovered = $null
    $observer.Dispose()
    $observer = $null

    # Closing the job handle is what Windows does when the updater process
    # dies. A child in the job must not outlive that moment and keep installing.
    $installerJob = New-DshUpdaterJobGuard
    $jobChild = Start-Process -FilePath $pin -ArgumentList '-n', '120', '127.0.0.1' -WindowStyle Hidden -PassThru
    $spawned += $jobChild
    $installerJob.AddProcess($jobChild.Id)
    $installerJob.Dispose()
    $jobChildExited = $jobChild.WaitForExit(5000)
    Assert-True ($jobChildExited -and $jobChild.HasExited) 'closing the updater job handle terminates the bound installer child'
} finally {
    if ($observer) { $observer.Dispose() }
    if ($lease) { Exit-DshUpdaterMaintenance $lease }
    if ($recovered) { Exit-DshUpdaterMaintenance $recovered }
    if ($holder -and -not $holder.HasExited) { try { Stop-Process -Id $holder.Id -Force -ErrorAction SilentlyContinue } catch { } }
    foreach ($p in $spawned) {
        if ($p -and -not $p.HasExited) { try { Stop-Process -Id $p.Id -Force -ErrorAction SilentlyContinue } catch { } }
    }
    if (Test-Path -LiteralPath $work) { Remove-Item -LiteralPath $work -Recurse -Force -ErrorAction SilentlyContinue }
}

Write-Host "windows-processes: $passed cases passed"
