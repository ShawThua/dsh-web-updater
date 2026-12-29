#requires -Version 5.1

function Get-InstallDirProcesses {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$InstallDir,
        [int]$ExcludePid = 0
    )

    if (-not $InstallDir) { return @() }
    $prefix = [System.IO.Path]::GetFullPath($InstallDir).TrimEnd('\', '/') + [System.IO.Path]::DirectorySeparatorChar

    try {
        $rows = @(Get-CimInstance -ClassName Win32_Process -ErrorAction Stop)
        $found = foreach ($row in $rows) {
            $id = [int]$row.ProcessId
            if ($ExcludePid -gt 0 -and $id -eq $ExcludePid) { continue }
            $exe = [string]$row.ExecutablePath
            if ($exe -and $exe.StartsWith($prefix, [System.StringComparison]::OrdinalIgnoreCase)) {
                [pscustomobject]@{ ProcessId = $id; Name = [string]$row.Name; ExecutablePath = $exe }
            }
        }
        return @($found | Sort-Object ProcessId)
    } catch {
        # CIM is unavailable on a few hardened machines; Get-Process exposes Path too.
        $found = foreach ($p in @(Get-Process -ErrorAction SilentlyContinue)) {
            if ($ExcludePid -gt 0 -and $p.Id -eq $ExcludePid) { continue }
            $exe = $null
            try { $exe = [string]$p.Path } catch { }
            if ($exe -and $exe.StartsWith($prefix, [System.StringComparison]::OrdinalIgnoreCase)) {
                [pscustomobject]@{ ProcessId = $p.Id; Name = $p.ProcessName; ExecutablePath = $exe }
            }
        }
        return @($found | Sort-Object ProcessId)
    }
}

function Stop-InstallDirProcesses {
    # Defence in depth for the 0.4 directory-swap installer: child processes
    # started from the install directory can outlive the Host and keep files
    # there open (the Windows Job runners or the CUA shared helper, which waits
    # out a grace period). Give them a short chance to exit, then end them.
    # This deliberately does NOT claim to find an external app that reaches
    # into the directory through its own links or handles; the maintenance
    # lock in maintenance-lock.ps1 is the coordination point for such apps.
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$InstallDir,
        [double]$GraceSeconds = 2,
        [double]$TimeoutSeconds = 15,
        [int]$ExcludePid = $PID,
        [scriptblock]$Log = $null
    )

    if (-not $InstallDir) { return $true }
    $started = Get-Date
    $killAfter = $started.AddSeconds($GraceSeconds)
    $deadline = $started.AddSeconds($TimeoutSeconds)
    $killTried = @{}
    $announced = $false
    $cleared = $false

    while ($true) {
        $left = @(Get-InstallDirProcesses -InstallDir $InstallDir -ExcludePid $ExcludePid)
        if ($left.Count -eq 0) {
            if ($Log -and -not $cleared) { & $Log 'Install directory is free of leftover processes.' }
            return $true
        }
        if ($Log -and -not $announced) {
            & $Log ('Leftover processes to clear: ' + (($left | ForEach-Object { "$($_.Name) pid=$($_.ProcessId)" }) -join ', '))
            $announced = $true
        }

        $now = Get-Date
        if ($now -ge $killAfter) {
            foreach ($p in $left) {
                $key = [string]$p.ProcessId
                if ($killTried.ContainsKey($key)) { continue }
                $killTried[$key] = $true
                try {
                    Stop-Process -Id $p.ProcessId -Force -ErrorAction Stop
                    if ($Log) { & $Log "Ended process still using the install directory: $($p.Name) pid=$($p.ProcessId)" }
                } catch {
                    if ($Log) { & $Log "Could not end leftover process: $($p.Name) pid=$($p.ProcessId): $($_.Exception.Message)" }
                }
            }
        }
        if ($now -ge $deadline) {
            if ($Log) {
                & $Log ('Install directory still has leftover processes: ' + (($left | ForEach-Object { "$($_.Name) pid=$($_.ProcessId)" }) -join ', '))
            }
            return $false
        }
        Start-Sleep -Milliseconds 300
    }
}
