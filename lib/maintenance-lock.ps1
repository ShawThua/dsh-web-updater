#requires -Version 5.1

# The updater holds this Windows named mutex from before it stops the old Host
# until the installation script exits. Other local helpers (for example a
# user-owned watchdog) can try to acquire it for zero milliseconds and defer
# while an update is in progress. Because this is a kernel object, Windows
# releases it if the updater crashes; there is no stale marker to expire.
$script:DshUpdaterMaintenanceMutexName = 'Local\DshWebUpdater.Install'

function Get-DshUpdaterMaintenanceMutexName {
    return $script:DshUpdaterMaintenanceMutexName
}

function Enter-DshUpdaterMaintenance {
    [CmdletBinding()]
    param(
        [int]$TimeoutMilliseconds = 0,
        [string]$Name = ''
    )

    if (-not $Name) { $Name = $script:DshUpdaterMaintenanceMutexName }
    $mutex = [System.Threading.Mutex]::new($false, $Name)
    $owned = $false
    try {
        if ($TimeoutMilliseconds -le 0) {
            try { $owned = $mutex.WaitOne(0) }
            catch [System.Threading.AbandonedMutexException] { $owned = $true }
        } else {
            try { $owned = $mutex.WaitOne($TimeoutMilliseconds) }
            catch [System.Threading.AbandonedMutexException] { $owned = $true }
        }
    } catch {
        $mutex.Dispose()
        throw
    }
    if (-not $owned) {
        $mutex.Dispose()
        return $null
    }
    return $mutex
}

function Exit-DshUpdaterMaintenance {
    param([System.Threading.Mutex]$Mutex)
    if ($null -eq $Mutex) { return }
    try { $Mutex.ReleaseMutex() }
    catch { }
    finally { $Mutex.Dispose() }
}

# An updater crash must not leave the installer running after the mutex is
# released. The installer is placed in a Job Object with KILL_ON_JOB_CLOSE;
# the job handle lives in the updater process, so Windows terminates the
# installer (and its children) if that process dies.
if (-not ('DshUpdater.JobGuard' -as [type])) {
    Add-Type -TypeDefinition @'
using System;
using System.ComponentModel;
using System.Runtime.InteropServices;

namespace DshUpdater {
    [StructLayout(LayoutKind.Sequential)]
    internal struct JobBasicLimitInformation {
        public long PerProcessUserTimeLimit;
        public long PerJobUserTimeLimit;
        public uint LimitFlags;
        public UIntPtr MinimumWorkingSetSize;
        public UIntPtr MaximumWorkingSetSize;
        public uint ActiveProcessLimit;
        public UIntPtr Affinity;
        public uint PriorityClass;
        public uint SchedulingClass;
    }

    [StructLayout(LayoutKind.Sequential)]
    internal struct JobIoCounters {
        public ulong ReadOperationCount;
        public ulong WriteOperationCount;
        public ulong OtherOperationCount;
        public ulong ReadTransferCount;
        public ulong WriteTransferCount;
        public ulong OtherTransferCount;
    }

    [StructLayout(LayoutKind.Sequential)]
    internal struct JobExtendedLimitInformation {
        public JobBasicLimitInformation BasicLimitInformation;
        public JobIoCounters IoInfo;
        public UIntPtr ProcessMemoryLimit;
        public UIntPtr JobMemoryLimit;
        public UIntPtr PeakProcessMemoryUsed;
        public UIntPtr PeakJobMemoryUsed;
    }

    public sealed class JobGuard : IDisposable {
        [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
        private static extern IntPtr CreateJobObject(IntPtr jobAttributes, string name);
        [DllImport("kernel32.dll", SetLastError = true)]
        private static extern bool SetInformationJobObject(IntPtr job, int infoClass, IntPtr info, uint length);
        [DllImport("kernel32.dll", SetLastError = true)]
        private static extern bool AssignProcessToJobObject(IntPtr job, IntPtr process);
        [DllImport("kernel32.dll", SetLastError = true)]
        private static extern IntPtr OpenProcess(uint access, bool inheritHandle, int processId);
        [DllImport("kernel32.dll", SetLastError = true)]
        private static extern bool CloseHandle(IntPtr handle);

        private IntPtr handle;

        public JobGuard() {
            handle = CreateJobObject(IntPtr.Zero, null);
            if (handle == IntPtr.Zero) throw new Win32Exception(Marshal.GetLastWin32Error());
            JobExtendedLimitInformation info = new JobExtendedLimitInformation();
            info.BasicLimitInformation.LimitFlags = 0x2000; // JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE
            int size = Marshal.SizeOf(typeof(JobExtendedLimitInformation));
            IntPtr buffer = Marshal.AllocHGlobal(size);
            try {
                Marshal.StructureToPtr(info, buffer, false);
                if (!SetInformationJobObject(handle, 9, buffer, (uint)size)) {
                    int code = Marshal.GetLastWin32Error();
                    CloseHandle(handle);
                    handle = IntPtr.Zero;
                    throw new Win32Exception(code);
                }
            } finally {
                Marshal.FreeHGlobal(buffer);
            }
        }

        public void AddProcess(int processId) {
            if (handle == IntPtr.Zero) throw new ObjectDisposedException("JobGuard");
            IntPtr process = OpenProcess(0x0101, false, processId); // SET_QUOTA | TERMINATE
            if (process == IntPtr.Zero) throw new Win32Exception(Marshal.GetLastWin32Error());
            try {
                if (!AssignProcessToJobObject(handle, process)) throw new Win32Exception(Marshal.GetLastWin32Error());
            } finally {
                CloseHandle(process);
            }
        }

        public void Dispose() {
            if (handle == IntPtr.Zero) return;
            IntPtr old = handle;
            handle = IntPtr.Zero;
            CloseHandle(old);
        }
    }
}
'@
}

function New-DshUpdaterJobGuard {
    return [DshUpdater.JobGuard]::new()
}
