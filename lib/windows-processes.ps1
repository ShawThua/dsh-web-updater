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
    # The 0.4 installer swaps the whole install directory with MoveFileExW.
    # Child processes started from that directory (the Windows Job runners and
    # the CUA helper, which waits out a 60 s grace period) keep executable
    # mappings open after the Host is killed, so the rename fails with error 5.
    # Give them a short chance to exit, then end the remaining processes.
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

    while ($true) {
        $left = @(Get-InstallDirProcesses -InstallDir $InstallDir -ExcludePid $ExcludePid)
        if ($left.Count -eq 0) { return $true }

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
        if ($now -ge $deadline) { return $false }
        Start-Sleep -Milliseconds 300
    }
}
