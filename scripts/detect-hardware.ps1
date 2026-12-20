#requires -Version 7.2
[CmdletBinding()]
param([ValidateRange(0,4096)][double]$VramGiB, [ValidateRange(1,65536)][double]$RamGiB)
$source = 'unknown/shared'
$memory = 0
if ($PSBoundParameters.ContainsKey('RamGiB')) {
    $memory = $RamGiB
} elseif ($IsWindows) {
    $memory = (Get-CimInstance Win32_ComputerSystem -ErrorAction Stop).TotalPhysicalMemory / 1GB
} elseif ($IsMacOS) {
    $memory = [double](sysctl -n hw.memsize) / 1GB
} elseif ($IsLinux) {
    $memory = [double]((Get-Content /proc/meminfo -First 1) -split '\s+')[1] / 1MB
}
if ($memory -le 0) { throw 'Cannot read RAM. Supply -RamGiB.' }

if ($PSBoundParameters.ContainsKey('VramGiB')) {
    $source = 'override'
} else {
    # AdapterRAM is a 32-bit field on Windows. Do not use it for large GPUs.
    if (Get-Command nvidia-smi -ErrorAction Ignore) {
        $sizes = nvidia-smi --query-gpu=memory.total --format=csv,noheader,nounits 2>$null |
            Where-Object { $_ -match '^\s*\d+\s*$' } | ForEach-Object { [double]$_ / 1024 }
        if ($sizes) {
            $VramGiB = ($sizes | Measure-Object -Maximum).Maximum
            $source = 'nvidia-smi'
        }
    }
    if ($IsLinux) {
        foreach ($file in Get-ChildItem '/sys/class/drm/card*/device/mem_info_vram_total' -ErrorAction Ignore) {
            $size = [double](Get-Content $file.FullName) / 1GB
            if ($size -gt $VramGiB) { $VramGiB = $size; $source = 'DRM' }
        }
    }
    if ($IsWindows) {
        $key = 'HKLM:\SYSTEM\CurrentControlSet\Control\Class\{4d36e968-e325-11ce-bfc1-08002be10318}'
        foreach ($gpu in Get-CimInstance Win32_VideoController -ErrorAction Stop) {
            if ($gpu.ConfigManagerErrorCode -ne 0 -or $gpu.PNPDeviceID -notlike 'PCI\*') { continue }
            $driver = (Get-ItemProperty "HKLM:\SYSTEM\CurrentControlSet\Enum\$($gpu.PNPDeviceID)" -ErrorAction Ignore).Driver
            if ($driver -notmatch '\\(\d{4})$') { continue }
            $bytes = (Get-ItemProperty "$key\$($Matches[1])" -ErrorAction Ignore).'HardwareInformation.qwMemorySize'
            if ($bytes -is [long] -and $bytes / 1GB -gt $VramGiB) {
                $VramGiB = $bytes / 1GB
                $source = 'Windows driver'
            }
        }
    }
}
[pscustomobject]@{
    OS = [Runtime.InteropServices.RuntimeInformation]::OSDescription
    LogicalProcessors = [Environment]::ProcessorCount
    RamGiB = [math]::Round($memory,2)
    VramGiB = [math]::Round($VramGiB,2)
    VramSource = $source
}
