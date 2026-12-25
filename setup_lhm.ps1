$ErrorActionPreference = "SilentlyContinue"
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

Write-Host "[1/5] Adding Windows Defender exclusions & cleaning blocked driver..." -ForegroundColor Cyan
$BinDir = $PSScriptRoot
if (-not (Test-Path $BinDir)) { New-Item -ItemType Directory -Path $BinDir -Force | Out-Null }
Add-MpPreference -ExclusionPath $BinDir -ErrorAction SilentlyContinue
Add-MpPreference -ExclusionPath "$env:TEMP" -ErrorAction SilentlyContinue
Add-MpPreference -ExclusionProcess "powershell.exe" -ErrorAction SilentlyContinue
Add-MpPreference -ExclusionProcess "nocboard-agent.exe" -ErrorAction SilentlyContinue
sc.exe stop LibreHardwareMonitorLib 2>$null | Out-Null
sc.exe delete LibreHardwareMonitorLib 2>$null | Out-Null
sc.exe stop WinRing0_1_2_0 2>$null | Out-Null
sc.exe delete WinRing0_1_2_0 2>$null | Out-Null

Write-Host "[2/5] Installing PawnIO & LibreHardwareMonitorLib..." -ForegroundColor Cyan
$LhmDir = "$BinDir\LHM"
if (-not (Test-Path "$LhmDir\LibreHardwareMonitorLib.dll")) {
    New-Item -ItemType Directory -Path $LhmDir -Force | Out-Null
    $TmpDir = Join-Path $env:TEMP "lhm_pkg"
    if (Test-Path $TmpDir) { Remove-Item $TmpDir -Recurse -Force }
    New-Item -ItemType Directory -Path $TmpDir | Out-Null
    $Url = "https://www.nuget.org/api/v2/package/LibreHardwareMonitorLib/0.9.3"
    $ZipPath = Join-Path $TmpDir "lhm.zip"
    try {
        Invoke-WebRequest -Uri $Url -OutFile $ZipPath -UseBasicParsing
        tar.exe -xf $ZipPath -C $TmpDir
        $Dll = Get-ChildItem -Path $TmpDir -Recurse -Filter "LibreHardwareMonitorLib.dll" |
               Where-Object { $_.FullName -like "*\lib\net472\*" } | Select-Object -First 1
        if (-not $Dll) {
            $Dll = Get-ChildItem -Path $TmpDir -Recurse -Filter "LibreHardwareMonitorLib.dll" |
                   Where-Object { $_.FullName -like "*\lib*" } | Select-Object -First 1
        }
        if ($Dll) {
            Copy-Item -Path "$($Dll.DirectoryName)\*" -Destination $LhmDir -Force
        }
    } catch {
        Write-Host "[WARN] NuGet download failed, trying GitHub..." -ForegroundColor Yellow
        $GhZip = "$env:TEMP\LHM_gh.zip"
        $GhExt = "$env:TEMP\LHM_gh_ext"
        Invoke-WebRequest -Uri "https://github.com/LibreHardwareMonitor/LibreHardwareMonitor/releases/latest/download/LibreHardwareMonitor.zip" -OutFile $GhZip -UseBasicParsing
        if (Test-Path $GhExt) { Remove-Item $GhExt -Recurse -Force }
        Expand-Archive -Path $GhZip -DestinationPath $GhExt -Force
        Get-ChildItem -Path $GhExt -Filter "LibreHardwareMonitorLib.dll" -Recurse | ForEach-Object {
            Copy-Item $_.FullName -Destination $LhmDir -Force
            Unblock-File -Path $_.FullName
        }
        Remove-Item $GhZip, $GhExt -Recurse -Force
    }
    Remove-Item $TmpDir -Recurse -Force
}

# PawnIO
if (-not (Test-Path "C:\Program Files\PawnIO\PawnIO.sys")) {
    $PawnUrl = "https://github.com/namazso/PawnIO.Setup/releases/latest/download/PawnIO_setup.exe"
    $PawnTmp = "$env:TEMP\PawnIO_setup.exe"
    try {
        Invoke-WebRequest -Uri $PawnUrl -OutFile $PawnTmp -UseBasicParsing
        if (Test-Path $PawnTmp) {
            Start-Process -FilePath $PawnTmp -ArgumentList "-install","-silent" -Wait
            Remove-Item $PawnTmp -Force
        }
    } catch {}
}

Write-Host "[3/5] Creating sensor script get_hw.ps1 (CPU Temp + SMART Good/Unideal/Bad)..." -ForegroundColor Cyan
$HwScript = @'
param([string]$Mode = "temp", [string]$Arg1 = "")
$ErrorActionPreference = "SilentlyContinue"
$BinDir = $PSScriptRoot
$DllPath = "$BinDir\LHM\LibreHardwareMonitorLib.dll"
$CacheFile = "$BinDir\hw_cache.json"
# Коды: 0-100 = % здоровья SSD | 101 = Good | 102 = Bad | 103 = Unideal

function Get-CpuTemp {
    if (-not (Test-Path $DllPath)) { return 0 }
    Add-Type -Path $DllPath
    $pc = New-Object LibreHardwareMonitor.Hardware.Computer
    $pc.IsCpuEnabled = $true
    $pc.Open()
    $maxTemp = 0
    foreach ($hw in $pc.Hardware) {
        if ($hw.HardwareType -eq [LibreHardwareMonitor.Hardware.HardwareType]::Cpu) {
            $hw.Update()
            foreach ($s in $hw.Sensors) {
                if ($s.SensorType -eq [LibreHardwareMonitor.Hardware.SensorType]::Temperature -and $s.Value -gt 0 -and $s.Value -lt 130) {
                    if ($s.Value -gt $maxTemp) { $maxTemp = [math]::Round($s.Value, 1) }
                }
            }
            foreach ($sub in $hw.SubHardware) {
                $sub.Update()
                foreach ($s in $sub.Sensors) {
                    if ($s.SensorType -eq [LibreHardwareMonitor.Hardware.SensorType]::Temperature -and $s.Value -gt 0 -and $s.Value -lt 130) {
                        if ($s.Value -gt $maxTemp) { $maxTemp = [math]::Round($s.Value, 1) }
                    }
                }
            }
        }
    }
    $pc.Close()
    if ($maxTemp -le 0) {
        $tz = Get-WmiObject MSAcpi_ThermalZoneTemperature -Namespace "root/wmi" | Select-Object -First 1
        if ($tz -and $tz.CurrentTemperature -gt 2732) {
            $maxTemp = [math]::Round(($tz.CurrentTemperature - 2732) / 10.0, 1)
        }
    }
    return $maxTemp
}

function Get-HddSmartStatus {
    param([int]$DiskNumber)
    $status = 101
    try {
        $attrs = Get-CimInstance -Namespace "Root\Microsoft\Windows\Storage" -ClassName "MSFT_DiskSmartData" |
                 Where-Object { $_.DiskNumber -eq $DiskNumber }
        if (-not $attrs) { return $status }
        foreach ($a in $attrs) {
            $id = [int]$a.AttributeId
            $raw = 0
            if ($a.RawValues) {
                $rv = $a.RawValues
                if ($rv -is [byte[]] -and $rv.Count -ge 4) {
                    $raw = [int]$rv[0] + ([int]$rv[1] * 256) + ([int]$rv[2] * 65536) + ([int]$rv[3] * 16777216)
                }
            } elseif ($a.RawValue) {
                $raw = [int]$a.RawValue
            }
            $cur = [int]$a.CurrentValue
            $thr = [int]$a.Threshold
            if ($id -eq 5) {
                if ($thr -gt 0 -and $cur -lt $thr) { return 102 }
                if ($raw -gt 0 -and $status -eq 101) { $status = 103 }
            }
            if ($id -eq 187 -and $raw -gt 0) { return 102 }
            if ($id -eq 188 -and $raw -gt 100 -and $status -eq 101) { $status = 103 }
            if ($id -eq 196 -and $raw -gt 10 -and $status -eq 101) { $status = 103 }
            if ($id -eq 197) {
                if ($thr -gt 0 -and $cur -lt $thr) { return 102 }
                if ($raw -gt 0 -and $status -eq 101) { $status = 103 }
            }
            if ($id -eq 198 -and $raw -gt 0) { return 102 }
        }
    } catch {}
    return $status
}

function Update-DiskCache {
    if (-not (Test-Path $DllPath)) { return $null }
    Add-Type -Path $DllPath
    $pc = New-Object LibreHardwareMonitor.Hardware.Computer
    $pc.IsStorageEnabled = $true
    $pc.Open()
    $storageList = @()
    foreach ($hw in $pc.Hardware) {
        if ($hw.HardwareType -eq [LibreHardwareMonitor.Hardware.HardwareType]::Storage) {
            $hw.Update()
            $life = -1
            $fail = $false
            foreach ($s in $hw.Sensors) {
                if ($s.SensorType -eq [LibreHardwareMonitor.Hardware.SensorType]::Level) {
                    if ($s.Name -match "Life|Remaining|Wear|Health|Available Spare|Percentage Used") {
                        if ($s.Value -ne $null -and $s.Value -ge 0 -and $s.Value -le 100) {
                            if ($s.Name -match "Percentage Used|Wear Level") {
                                $life = [math]::Round(100 - $s.Value, 0)
                            } else {
                                $life = [math]::Round($s.Value, 0)
                            }
                        }
                    }
                }
                if ($s.Name -match "Critical Warning|Failed" -and $s.Value -gt 0) {
                    $fail = $true
                }
            }
            $val = 101
            if ($fail) { $val = 102 }
            elseif ($life -ge 0) { $val = $life }
            $storageList += @{
                Name = "$($hw.Name)".Trim()
                NormName = ("$($hw.Name)" -replace '[^a-zA-Z0-9]', '').ToUpper()
                Id = "$($hw.Identifier)".Trim()
                Val = $val
                HasLife = ($life -ge 0)
            }
        }
    }
    $pc.Close()

    $physDisks = @{}
    try {
        foreach ($pd in Get-PhysicalDisk) {
            $dn = [int]$pd.DeviceId
            $physDisks[$dn] = "$($pd.MediaType)".ToUpper()
        }
    } catch {}

    $sysDiskIdx = -1
    $sysDrive = ($env:SystemDrive -replace ':','').ToUpper()
    if (-not $sysDrive) { $sysDrive = "C" }
    $links = Get-WmiObject Win32_LogicalDiskToPartition
    foreach ($l in $links) {
        if ($l.Dependent -match "DeviceID=`"$sysDrive`:`"") {
            if ($l.Antecedent -match "Disk #(\d+)") {
                $sysDiskIdx = [int]$matches[1]
                break
            }
        }
    }
    $wmiDisks = Get-WmiObject Win32_DiskDrive |
                Where-Object { $_.InterfaceType -ne "USB" -and $_.Model -notmatch "Virtual|VMware|VBOX|QEMU|Msft" } |
                Sort-Object Index
    if ($sysDiskIdx -lt 0 -and $wmiDisks) {
        $sysDiskIdx = [int]($wmiDisks | Select-Object -First 1).Index
    }

    $rawDisks = @()
    foreach ($d in $wmiDisks) {
        $idx = [int]$d.Index
        $model = "$($d.Model)".Trim()
        $normModel = ($model -replace '[^a-zA-Z0-9]', '').ToUpper()
        $isSys = ($idx -eq $sysDiskIdx)
        $matchedSt = $null
        foreach ($st in $storageList) {
            if ($st.Id -match "/$idx$") { $matchedSt = $st; break }
        }
        if (-not $matchedSt -and $normModel) {
            foreach ($st in $storageList) {
                if ($st.NormName -and ($st.NormName.Contains($normModel) -or $normModel.Contains($st.NormName))) {
                    $matchedSt = $st; break
                }
            }
        }
        $isSsd = $false
        if ($physDisks.ContainsKey($idx)) {
            if ($physDisks[$idx] -eq "SSD") { $isSsd = $true }
            elseif ($physDisks[$idx] -eq "HDD") { $isSsd = $false }
        }
        if ($model -match "SSD|NVMe|M\.2|WDS\d|SA400|SUV\d|KC\d|A2000|A400|MX500|BX500|MZ-|850|860|870|960|970|980|990|SPCC|SU630|SU650|SU800|SX8200|AS350|AS340|GP-GSTFS|PATRIOT|KINGSTON|CRUCIAL|SAMSUNG|ADATA|TEAMGROUP|INTEL SSD|MICRON|WD_BLACK|WD_BLUE.*SSD") {
            $isSsd = $true
        }
        if ($model -match "ST\d{3,4}DM|ST\d{3,4}DX|ST\d{3,4}VN|ST\d{3,4}VX|WD\d{2,4}EZ|WD\d{2,4}EF|WD\d{2,4}PU|WD\d{2,4}FA|HDWD|DT01ACA|MQ01|MQ04|HGST|TOSHIBA|SEAGATE|BARRACUDA") {
            $isSsd = $false
        }
        if ($matchedSt -and $matchedSt.HasLife) { $isSsd = $true }

        $kind = if ($isSsd) { "SSD" } else { "HDD" }
        $base = if ($isSys) { "System $kind" } else { $kind }
        $val = if ($matchedSt) { $matchedSt.Val } else { 101 }

        if ($isSsd) {
            if ($val -eq 101 -or $val -eq 102) {
                try {
                    $rel = Get-PhysicalDisk | Where-Object { $_.DeviceId -eq "$idx" } | Get-StorageReliabilityCounter
                    if ($rel) {
                        if ($rel.Wear -ne $null -and $rel.Wear -ge 0 -and $rel.Wear -le 100) {
                            $val = [math]::Round(100 - $rel.Wear, 0)
                        }
                        if ($rel.EnduranceRemaining -ne $null -and $rel.EnduranceRemaining -ge 0 -and $rel.EnduranceRemaining -le 100) {
                            $val = [math]::Round($rel.EnduranceRemaining, 0)
                        }
                    }
                } catch {}
            }
        } else {
            $val = Get-HddSmartStatus -DiskNumber $idx
        }
        $rawDisks += @{ Idx = "$idx"; IsSys = $isSys; Base = $base; Val = $val }
    }

    $counts = @{}
    foreach ($rd in $rawDisks) {
        if (-not $counts.ContainsKey($rd.Base)) { $counts[$rd.Base] = 0 }
        $counts[$rd.Base]++
    }
    $seen = @{}
    $finalDisks = @{}
    $lld = @()
    foreach ($rd in $rawDisks) {
        $b = $rd.Base
        if (-not $seen.ContainsKey($b)) { $seen[$b] = 0 }
        $seen[$b]++
        $lbl = if ($counts[$b] -gt 1) { "$b $($seen[$b])" } else { $b }
        $finalDisks[$rd.Idx] = $rd.Val
        $lld += @{ "{#DISKLABEL}" = $lbl; "{#DISKIDX}" = $rd.Idx; "{#DISKISSYS}" = $rd.IsSys }
    }
    $sysVal = 101
    foreach ($rd in $rawDisks) { if ($rd.IsSys) { $sysVal = $rd.Val; break } }

    $data = @{
        ts = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds()
        sysVal = $sysVal
        disks = $finalDisks
        lld = $lld
    }
    $json = $data | ConvertTo-Json -Depth 5 -Compress
    $utf8NoBom = New-Object System.Text.UTF8Encoding($false)
    [System.IO.File]::WriteAllText($CacheFile, $json, $utf8NoBom)
    return $data
}

if ($Mode -eq "temp") {
    $t = Get-CpuTemp
    Write-Output ("$t".Replace(',', '.'))
    exit 0
}
$now = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds()
$data = $null
if (Test-Path $CacheFile) {
    try {
        $rawJson = [System.IO.File]::ReadAllText($CacheFile, (New-Object System.Text.UTF8Encoding($false)))
        $parsed = $rawJson | ConvertFrom-Json
        if ($parsed -and ($now - [long]$parsed.ts) -lt 120) { $data = $parsed }
    } catch {}
}
if (-not $data) { $data = Update-DiskCache }
if (-not $data) {
    if ($Mode -eq "discovery") { Write-Output '{"data":[]}' }
    else { Write-Output "101" }
    exit 0
}
if ($Mode -eq "discovery") {
    $arr = @($data.lld)
    if ($arr.Count -eq 0) { Write-Output '{"data":[]}' }
    else {
        $out = @{ data = $arr } | ConvertTo-Json -Depth 4 -Compress
        Write-Output $out
    }
}
elseif ($Mode -eq "disk") {
    if ($Arg1 -eq "") {
        Write-Output ("$($data.sysVal)".Replace(',', '.'))
    } else {
        $p = $data.disks.PSObject.Properties[$Arg1]
        if ($p) { Write-Output ("$($p.Value)".Replace(',', '.')) } else { Write-Output "101" }
    }
}
'@
$utf8NoBom = New-Object System.Text.UTF8Encoding($false)
[System.IO.File]::WriteAllText("$BinDir\get_hw.ps1", $HwScript, $utf8NoBom)
if (Test-Path "$BinDir\hw_cache.json") { Remove-Item "$BinDir\hw_cache.json" -Force }

Write-Host "[4/5] Restarting NocBoardAgent service..." -ForegroundColor Cyan
Restart-Service -Name "NocBoardAgent" -Force -ErrorAction SilentlyContinue

Write-Host "`n[5/5] Testing sensors:" -ForegroundColor Green
Write-Host -NoNewline "CPU Temp: "
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "$BinDir\get_hw.ps1" temp
Write-Host -NoNewline "Discovery: "
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "$BinDir\get_hw.ps1" discovery
$d = powershell.exe -NoProfile -ExecutionPolicy Bypass -File "$BinDir\get_hw.ps1" discovery
if ($d -match '\{.*\}') {
    $jsonPart = $d | ConvertFrom-Json
    foreach ($item in $jsonPart.data) {
        $idx = $item.'{#DISKIDX}'
        $lbl = $item.'{#DISKLABEL}'
        $val = powershell.exe -NoProfile -ExecutionPolicy Bypass -File "$BinDir\get_hw.ps1" disk $idx
        Write-Host "Disk $idx ($lbl): $val"
    }
}