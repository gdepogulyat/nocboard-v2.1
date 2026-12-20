$ErrorActionPreference = 'Stop'
$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $isAdmin) {
    Write-Host "[ERROR] Run as Administrator!" -ForegroundColor Red
    Read-Host "Press Enter to exit"
    exit 1
}
$BinDir = $PSScriptRoot
$LhmDir = "$BinDir\LHM"
Add-MpPreference -ExclusionPath $BinDir -ErrorAction SilentlyContinue
if (-not (Test-Path "$LhmDir\LibreHardwareMonitorLib.dll")) {
    New-Item -ItemType Directory -Path $LhmDir -Force | Out-Null
    Write-Host "[1/4] Downloading LibreHardwareMonitorLib 0.9.3..." -ForegroundColor Cyan
    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
    $TmpDir = "C:\Windows\Temp\nocboard_lhm"
    if (Test-Path $TmpDir) { Remove-Item $TmpDir -Recurse -Force }
    New-Item -ItemType Directory -Path $TmpDir | Out-Null
    $Url = "https://" + "www.nuget.org" + "/api/v2/package/LibreHardwareMonitorLib/0.9.3"
    $ZipPath = Join-Path $TmpDir "lhm.zip"
    curl.exe -L -s -S $Url -o $ZipPath
    tar.exe -xf $ZipPath -C $TmpDir
    $Dll = Get-ChildItem -Path $TmpDir -Recurse -Filter "LibreHardwareMonitorLib.dll" | Where-Object { $_.FullName -like "*\lib\net472*" } | Select-Object -First 1
    if (-not $Dll) {
        $Dll = Get-ChildItem -Path $TmpDir -Recurse -Filter "LibreHardwareMonitorLib.dll" | Where-Object { $_.FullName -like "*\lib\*" } | Select-Object -First 1
    }
    if (-not $Dll) {
        Write-Host "[ERROR] Runtime LibreHardwareMonitorLib.dll not found!" -ForegroundColor Red
        Read-Host "Press Enter to exit"
        exit 1
    }
    Copy-Item -Path "$($Dll.DirectoryName)\*" -Destination $LhmDir -Force
    Remove-Item $TmpDir -Recurse -Force
} else {
    Write-Host "[1/4] LibreHardwareMonitorLib already installed, updating scripts..." -ForegroundColor Cyan
}
Write-Host "[2/4] Creating sensor script get_hw.ps1..." -ForegroundColor Cyan
$SensorScript = @"
param([string]`$Metric)
`$ErrorActionPreference = 'SilentlyContinue'
`$sysSerial = `$null
`$sysTokens = @()
`$winHealth = `$null
`$diskObj = `$null
if (`$Metric -eq 'disk') {
    try {
        `$part = Get-Partition -DriveLetter C -ErrorAction Stop
        `$diskObj = Get-Disk -Number `$part.DiskNumber -ErrorAction Stop
        `$winHealth = `$diskObj.HealthStatus
        if (`$diskObj.SerialNumber) { `$sysSerial = `$diskObj.SerialNumber.Trim() }
        `$sysTokens = (`$diskObj.FriendlyName -replace 'NVMe|SCSI|Disk|Device|ATA', '' -split '\s+') | Where-Object { `$_.Length -ge 3 }
    } catch {}
}
function Get-HealthFromHw(`$hwItem) {
    `$hwItem.Update()
    `$sp = `$null
    foreach (`$s in `$hwItem.Sensors) {
        if (`$s.SensorType -eq 'Level') {
            if (`$s.Name -eq 'Percentage Used' -and `$s.Value -ge 0) { return [math]::Round(100 - `$s.Value, 0) }
            if (`$s.Name -match 'Remaining Life|Health|Wear' -and `$s.Value -ge 0) { return [math]::Round(`$s.Value, 0) }
            if (`$s.Name -eq 'Available Spare' -and `$s.Value -ge 0 -and `$sp -eq `$null) { `$sp = [math]::Round(`$s.Value, 0) }
        }
    }
    return `$sp
}
`$val = `$null
`$fallbackTemp = `$null
`$fallbackDisk = `$null
try {
    [System.Reflection.Assembly]::LoadFrom("$LhmDir\LibreHardwareMonitorLib.dll") | Out-Null
    `$comp = New-Object LibreHardwareMonitor.Hardware.Computer
    if (`$Metric -eq 'disk') { `$comp.IsStorageEnabled = `$true }
    if (`$Metric -eq 'temp') { `$comp.IsCpuEnabled = `$true; `$comp.IsMotherboardEnabled = `$true }
    `$comp.Open()
    foreach (`$hw in `$comp.Hardware) {
        if (`$Metric -eq 'temp') {
            `$hw.Update()
            foreach (`$sub in `$hw.SubHardware) { `$sub.Update() }
            `$all = @(`$hw.Sensors) + @(`$hw.SubHardware | ForEach-Object { `$_.Sensors })
            foreach (`$s in `$all) {
                if (`$s.SensorType -eq 'Temperature' -and `$s.Value -gt 0 -and `$s.Value -lt 130) {
                    if (`$s.Name -match 'Package|Tctl|Tdie|Core Average|CPU') { `$val = [math]::Round(`$s.Value, 1); break }
                    if (`$fallbackTemp -eq `$null) { `$fallbackTemp = [math]::Round(`$s.Value, 1) }
                }
            }
            if (`$val -ne `$null) { break }
        }
        if (`$Metric -eq 'disk') {
            `$hVal = Get-HealthFromHw `$hw
            if (`$hVal -ne `$null) {
                if (`$fallbackDisk -eq `$null) { `$fallbackDisk = `$hVal }
                `$isMatch = `$false
                if (`$sysSerial -and (`$hw.Identifier.ToString() -match [regex]::Escape(`$sysSerial) -or (`$hw | Get-Member -Name SerialNumber -ErrorAction SilentlyContinue) -and `$hw.SerialNumber -like "*`$sysSerial*")) {
                    `$isMatch = `$true
                }
                if (-not `$isMatch -and `$sysTokens.Count -gt 0) {
                    `$matchedCount = (`$sysTokens | Where-Object { `$hw.Name -like "*`$_*" }).Count
                    if (`$matchedCount -ge 1) { `$isMatch = `$true }
                }
                if (`$isMatch) { `$val = `$hVal; break }
            }
        }
    }
    `$comp.Close()
} catch {}
if (`$val -eq `$null -and `$Metric -eq 'temp') { `$val = `$fallbackTemp }
if (`$val -eq `$null -and `$Metric -eq 'temp') {
    try {
        `$wmiTemps = Get-CimInstance -Namespace root/WMI -ClassName MSAcpi_ThermalZoneTemperature -ErrorAction Stop | ForEach-Object { [math]::Round((`$_.CurrentTemperature - 2732) / 10, 1) } | Where-Object { `$_ -gt 20 -and `$_ -lt 125 }
        if (`$wmiTemps) { `$val = (`$wmiTemps | Measure-Object -Maximum).Maximum }
    } catch {}
}
if (`$val -eq `$null -and `$Metric -eq 'disk') { `$val = `$fallbackDisk }
if (`$val -eq `$null -and `$Metric -eq 'disk' -and `$diskObj) {
    try {
        `$rel = `$diskObj | Get-StorageReliabilityCounter -ErrorAction Stop
        if (`$rel.Wear -ne `$null -and `$rel.Wear -ge 0 -and `$rel.Wear -le 100) { `$val = [math]::Round(100 - `$rel.Wear, 0) }
    } catch {}
}
if (`$val -eq `$null -and `$Metric -eq 'disk' -and `$winHealth) {
    if (`$winHealth -eq 'Healthy') { `$val = 101 } else { `$val = 102 }
}
if (`$val -ne `$null) { `$val.ToString([System.Globalization.CultureInfo]::InvariantCulture) } else { "-1" }
"@
Set-Content -Path "$BinDir\get_hw.ps1" -Value $SensorScript -Encoding ASCII
Write-Host "[3/4] Restarting NocBoardAgent service..." -ForegroundColor Cyan
Restart-Service -Name "NocBoardAgent" -Force -ErrorAction SilentlyContinue
Write-Host "`n[4/4] Testing sensors (OS Disk C:):" -ForegroundColor Green
Write-Host -NoNewline "CPU Temp (C): "
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "$BinDir\get_hw.ps1" temp
Write-Host -NoNewline "OS Disk Health (101=OK, 102=FAIL): "
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "$BinDir\get_hw.ps1" disk