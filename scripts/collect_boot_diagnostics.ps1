[CmdletBinding()]
param(
    [int]$HoursBack = 168,
    [int]$MaxEvents = 120,
    [string]$OutputPath
)

# Read-only snapshot. This script does not stop processes, change services,
# edit the registry, modify Defender, reboot, or delete files.
$ErrorActionPreference = 'SilentlyContinue'
$now = Get-Date
$since = $now.AddHours(-1 * [math]::Abs($HoursBack))
$errors = New-Object System.Collections.Generic.List[object]

function Add-ReadError {
    param([string]$Source, [string]$Message)
    if ($Message) { $errors.Add([ordered]@{ Source = $Source; Message = $Message }) }
}

function Get-EventDataMap {
    param($Event)
    $map = [ordered]@{}
    try {
        $xml = [xml]$Event.ToXml()
        foreach ($data in $xml.Event.EventData.Data) {
            if ($data.Name) { $map[$data.Name] = [string]$data.'#text' }
        }
    } catch { Add-ReadError 'EventXml' $_.Exception.Message }
    return $map
}

function Get-SafeEvents {
    param([string]$LogName, [datetime]$StartTime, [int]$Maximum)
    try {
        return @(Get-WinEvent -FilterHashtable @{ LogName = $LogName; StartTime = $StartTime } -MaxEvents $Maximum)
    } catch {
        Add-ReadError $LogName $_.Exception.Message
        return @()
    }
}

function Convert-DateValue {
    param($Value)
    if ($null -eq $Value) { return $null }
    try { return ([datetime]$Value).ToString('o') } catch { return [string]$Value }
}

function Get-RunValues {
    $paths = @(
        'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run',
        'HKLM:\Software\Microsoft\Windows\CurrentVersion\Run',
        'HKLM:\Software\WOW6432Node\Microsoft\Windows\CurrentVersion\Run'
    )
    $items = @()
    foreach ($path in $paths) {
        try {
            $props = Get-ItemProperty -LiteralPath $path
            foreach ($p in $props.PSObject.Properties | Where-Object { $_.Name -notmatch '^PS' }) {
                $items += [ordered]@{ RegistryPath = $path; Name = $p.Name; Command = [string]$p.Value }
            }
        } catch { Add-ReadError "Run:$path" $_.Exception.Message }
    }
    return $items
}

function Get-StartupFolderItems {
    $items = @()
    $folders = @(
        [Environment]::GetFolderPath('Startup'),
        [Environment]::GetFolderPath('CommonStartup')
    ) | Where-Object { $_ }
    foreach ($folder in $folders) {
        try {
            foreach ($item in Get-ChildItem -LiteralPath $folder -Force) {
                $items += [ordered]@{ Folder = $folder; Name = $item.Name; FullName = $item.FullName; Exists = (Test-Path -LiteralPath $item.FullName) }
            }
        } catch { Add-ReadError "StartupFolder:$folder" $_.Exception.Message }
    }
    return $items
}

function Get-TargetProcesses {
    $names = @('MsMpEng','GoogleDriveFS','CrossDeviceService','PhoneExperienceHost','BackgroundDownload','ChatGPT','codex','Typeless','SoftwareUpdate')
    $items = @()
    try {
        foreach ($p in Get-Process -Name $names -ErrorAction SilentlyContinue) {
            $path = $null
            try { $path = $p.Path } catch {}
            $items += [ordered]@{ Name = $p.ProcessName; Id = $p.Id; RAM_MB = [math]::Round($p.WorkingSet64 / 1MB, 0); Path = $path }
        }
    } catch { Add-ReadError 'Processes' $_.Exception.Message }
    return $items
}

$isAdmin = $false
try {
    $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
    $isAdmin = ([Security.Principal.WindowsPrincipal]$identity).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
} catch { Add-ReadError 'Elevation' $_.Exception.Message }

$os = $null
try { $os = Get-CimInstance Win32_OperatingSystem } catch { Add-ReadError 'Win32_OperatingSystem' $_.Exception.Message }
$computer = $null
try { $computer = Get-CimInstance Win32_ComputerSystem } catch { Add-ReadError 'Win32_ComputerSystem' $_.Exception.Message }

$diagEvents = Get-SafeEvents 'Microsoft-Windows-Diagnostics-Performance/Operational' $since $MaxEvents
$systemEvents = Get-SafeEvents 'System' $since $MaxEvents
$applicationEvents = Get-SafeEvents 'Application' $since $MaxEvents
$updateEvents = Get-SafeEvents 'Microsoft-Windows-WindowsUpdateClient/Operational' $since 80

$bootSummaries = @()
$bootDelays = @()
foreach ($event in $diagEvents) {
    if ($event.Id -eq 100) {
        $d = Get-EventDataMap $event
        $message = $event.Message
        $boot = [regex]::Match($message, 'Boot Duration\s*:\s*(\d+)ms')
        $main = [regex]::Match($message, 'MainPathBootTime\s*:\s*(\d+)ms')
        $post = [regex]::Match($message, 'BootPostBootTime\s*:\s*(\d+)ms')
        $bootSummaries += [ordered]@{
            Time = Convert-DateValue $event.TimeCreated
            BootDurationMs = if ($boot.Success) { [int64]$boot.Groups[1].Value } elseif ($d.BootDuration) { [int64]$d.BootDuration } else { $null }
            MainPathBootTimeMs = if ($main.Success) { [int64]$main.Groups[1].Value } elseif ($d.MainPathBootTime) { [int64]$d.MainPathBootTime } else { $null }
            BootPostBootTimeMs = if ($post.Success) { [int64]$post.Groups[1].Value } elseif ($d.BootPostBootTime) { [int64]$d.BootPostBootTime } else { $null }
            UserSessionTimeMs = if ($d.UserSessionTime) { [int64]$d.UserSessionTime } else { $null }
            IsDegradation = if ($d.IsDegradation) { [string]$d.IsDegradation } else { $null }
        }
    } elseif ($event.Id -eq 101) {
        $message = $event.Message
        $file = [regex]::Match($message, 'File Name\s*:\s*(.+)')
        $friendly = [regex]::Match($message, 'Friendly Name\s*:\s*(.+)')
        $total = [regex]::Match($message, 'Total Time\s*:\s*(\d+)ms')
        $delay = [regex]::Match($message, 'Degradation Time\s*:\s*(\d+)ms')
        if ($file.Success) {
            $bootDelays += [ordered]@{
                Time = Convert-DateValue $event.TimeCreated
                File = $file.Groups[1].Value.Trim()
                FriendlyName = if ($friendly.Success) { $friendly.Groups[1].Value.Trim() } else { $null }
                TotalMs = if ($total.Success) { [int64]$total.Groups[1].Value } else { $null }
                DegradationMs = if ($delay.Success) { [int64]$delay.Groups[1].Value } else { $null }
            }
        }
    }
}

$systemErrorIds = @(41, 6008, 1001, 4101, 7000, 7009, 10110, 10111)
$systemErrors = @($systemEvents | Where-Object { $_.LevelDisplayName -in @('Critical','Error') -or $_.Id -in $systemErrorIds } | Select-Object -First 80 | ForEach-Object {
    [ordered]@{ Time = Convert-DateValue $_.TimeCreated; Id = $_.Id; Level = $_.LevelDisplayName; Provider = $_.ProviderName; Message = (($_.Message -replace '\s+', ' ').Trim()) }
})
$applicationErrors = @($applicationEvents | Where-Object { $_.Id -in @(1000,1001,1002) } | Select-Object -First 80 | ForEach-Object {
    [ordered]@{ Time = Convert-DateValue $_.TimeCreated; Id = $_.Id; Level = $_.LevelDisplayName; Provider = $_.ProviderName; Message = (($_.Message -replace '\s+', ' ').Trim()) }
})

$servicePatterns = @('WinDefend','wuauserv','BITS','CDPSvc','CDPUserSvc*','cbdhsvc*','gupdate','gupdatem','GoogleUpdater*','Intel(R) TPM Provisioning Service')
$services = @()
try {
    $allServices = Get-CimInstance Win32_Service
    $services = @($allServices | Where-Object {
        $svc = $_
        $isTarget = $false
        foreach ($pattern in $servicePatterns) { if ($svc.Name -like $pattern) { $isTarget = $true; break } }
        ($svc.StartMode -eq 'Auto') -or $isTarget
    } | Select-Object Name,DisplayName,State,StartMode,StartName,PathName)
} catch { Add-ReadError 'Services' $_.Exception.Message }

$startupCommands = @()
try { $startupCommands = @(Get-CimInstance Win32_StartupCommand | Select-Object Name,Command,Location,User) } catch { Add-ReadError 'Win32_StartupCommand' $_.Exception.Message }

$scheduledTasks = @()
try {
    foreach ($task in Get-ScheduledTask | Where-Object { $_.State -ne 'Disabled' }) {
        $triggerClasses = @($task.Triggers | ForEach-Object { $_.CimClass.CimClassName }) -join ','
        if ($triggerClasses -match 'Logon|Boot') {
            $info = $task | Get-ScheduledTaskInfo
            $scheduledTasks += [ordered]@{
                TaskPath = $task.TaskPath; TaskName = $task.TaskName; State = [string]$task.State
                TriggerClass = $triggerClasses; LastRun = Convert-DateValue $info.LastRunTime; LastResult = $info.LastTaskResult
                Actions = (@($task.Actions | ForEach-Object { ($_.Execute + ' ' + $_.Arguments).Trim() }) -join '; ')
            }
        }
    }
} catch { Add-ReadError 'ScheduledTasks' $_.Exception.Message }

$performance = @()
try {
    $counterPaths = @('\Processor(_Total)\% Processor Time','\Memory\Available MBytes','\PhysicalDisk(_Total)\% Disk Time','\PhysicalDisk(_Total)\Avg. Disk Queue Length')
    $samples = Get-Counter $counterPaths -SampleInterval 1 -MaxSamples 3
    $performance = @($samples.CounterSamples | ForEach-Object { [ordered]@{ Time = Convert-DateValue $_.Timestamp; Path = $_.Path; Value = [math]::Round($_.CookedValue, 1) } })
} catch { Add-ReadError 'PerformanceCounters' $_.Exception.Message }

$defender = $null
try { $defender = Get-MpComputerStatus | Select-Object AMProductVersion,AMRunningMode,AntivirusEnabled,RealTimeProtectionEnabled,IsTamperProtected,BehaviorMonitorEnabled,IoavProtectionEnabled,AntivirusSignatureLastUpdated } catch { Add-ReadError 'Defender' $_.Exception.Message }
$defenderPreferences = $null
try { $defenderPreferences = Get-MpPreference | Select-Object DisableRealtimeMonitoring,DisableBehaviorMonitoring,DisableIOAVProtection,ScanScheduleDay,ScanScheduleTime,ScanOnlyIfIdleEnabled,RandomizeScheduleTaskTimes } catch { Add-ReadError 'DefenderPreferences' $_.Exception.Message }

$tpm = $null
try { $tpm = Get-Tpm | Select-Object TpmPresent,TpmReady,TpmEnabled,TpmActivated,ManagedAuthLevel,ManufacturerIdTxt,ManufacturerVersion } catch { Add-ReadError 'TPM' $_.Exception.Message }

$disks = @()
try { $disks = @(Get-PhysicalDisk | Select-Object FriendlyName,MediaType,HealthStatus,OperationalStatus,@{Name='SizeGB';Expression={[math]::Round($_.Size / 1GB, 1)}}) } catch { Add-ReadError 'PhysicalDisk' $_.Exception.Message }
$logicalDisk = $null
try { $logicalDisk = Get-CimInstance Win32_LogicalDisk -Filter "DeviceID='C:'" | Select-Object DeviceID,VolumeName,@{Name='FreeGB';Expression={[math]::Round($_.FreeSpace / 1GB, 1)}},@{Name='SizeGB';Expression={[math]::Round($_.Size / 1GB, 1)}},@{Name='FreePercent';Expression={[math]::Round($_.FreeSpace / $_.Size * 100, 1)}} } catch { Add-ReadError 'LogicalDisk' $_.Exception.Message }

$result = [ordered]@{
    Schema = 'windows-boot-diagnostics/v1'
    CollectedAt = $now.ToString('o')
    ComputerName = $env:COMPUTERNAME
    IsAdministrator = $isAdmin
    CollectionWindowStart = $since.ToString('o')
    OS = if ($os) { [ordered]@{ Caption=$os.Caption; Version=$os.Version; Build=$os.BuildNumber; LastBootUpTime=Convert-DateValue $os.LastBootUpTime; LocalDateTime=Convert-DateValue $os.LocalDateTime } } else { $null }
    Computer = if ($computer) { [ordered]@{ Manufacturer=$computer.Manufacturer; Model=$computer.Model; RAM_GB=[math]::Round($computer.TotalPhysicalMemory / 1GB, 1) } } else { $null }
    BootSummaries = $bootSummaries | Select-Object -First 40
    BootDelayEvents = $bootDelays | Select-Object -First 100
    SystemBootMarkers = @($systemEvents | Where-Object { $_.Id -in @(12,13,25,27,32,42,107,6005,6006,6008) } | Select-Object -First 80 | ForEach-Object { [ordered]@{ Time=Convert-DateValue $_.TimeCreated; Id=$_.Id; Provider=$_.ProviderName; Message=(($_.Message -replace '\s+', ' ').Trim()) } })
    SystemErrors = $systemErrors
    ApplicationErrors = $applicationErrors
    WindowsUpdateEvents = @($updateEvents | Select-Object -First 50 | ForEach-Object { [ordered]@{ Time=Convert-DateValue $_.TimeCreated; Id=$_.Id; Level=$_.LevelDisplayName; Message=(($_.Message -replace '\s+', ' ').Trim()) } })
    StartupRunValues = Get-RunValues
    StartupFolders = Get-StartupFolderItems
    StartupCommands = $startupCommands
    LogonBootTasks = $scheduledTasks
    ServicesOfInterest = $services
    AutoServices = $autoServices
    TargetProcesses = Get-TargetProcesses
    PerformanceSamples = $performance
    Defender = $defender
    DefenderPreferences = $defenderPreferences
    TPM = $tpm
    PhysicalDisks = $disks
    SystemDrive = $logicalDisk
    Minidumps = @(if (Test-Path -LiteralPath 'C:\Windows\Minidump') { Get-ChildItem -LiteralPath 'C:\Windows\Minidump' -File | Sort-Object LastWriteTime -Descending | Select-Object -First 20 | ForEach-Object { [ordered]@{ Name=$_.Name; Length=$_.Length; LastWriteTime=Convert-DateValue $_.LastWriteTime } } })
    ReadErrors = $errors
}

$json = $result | ConvertTo-Json -Depth 10
if ($OutputPath) {
    $parent = Split-Path -Parent $OutputPath
    if ($parent -and -not (Test-Path -LiteralPath $parent)) { New-Item -ItemType Directory -Path $parent -Force | Out-Null }
    Set-Content -LiteralPath $OutputPath -Value $json -Encoding UTF8
    Write-Output $OutputPath
} else {
    Write-Output $json
}
