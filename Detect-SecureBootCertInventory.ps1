# Detect-SecureBootCertInventory.ps1
# Intune Remediation - Detection script (inventory only, no changes made)
# Output is captured by Intune (max 2048 chars) and visible per-device under Device Status
# Deploy settings: Run as SYSTEM | 64-bit PowerShell | UTF-8 no BOM

$issueList = [System.Collections.Generic.List[string]]::new()

$data = [ordered]@{
    host   = $env:COMPUTERNAME
    oem    = "N/A"
    model  = "N/A"
    bios   = "N/A"
    build  = "N/A"
    sb     = $false
    tpm    = "N/A"
    avUpd  = "N/A"
    bl     = "N/A"
    rk     = "N/A"
    ev1795 = 0
    issues = "none"
}

# System info
try {
    $cs         = Get-CimInstance Win32_ComputerSystem -ErrorAction Stop
    $biosObj    = Get-CimInstance Win32_BIOS -ErrorAction Stop
    $os         = Get-CimInstance Win32_OperatingSystem -ErrorAction Stop
    $data.oem   = $cs.Manufacturer.Trim()
    $data.model = $cs.Model.Trim()
    $data.bios  = $biosObj.ReleaseDate.ToString("yyyyMMdd")
    $data.build = $os.BuildNumber
} catch {}

# Secure Boot state
try {
    $data.sb = [bool](Confirm-SecureBootUEFI)
} catch {
    $data.sb = $false
}
if (-not $data.sb) { $issueList.Add("SB_DISABLED") }

# TPM version
try {
    $tpmObj   = Get-CimInstance -Namespace root/cimv2/Security/MicrosoftTpm `
                    -ClassName Win32_Tpm -ErrorAction Stop
    $data.tpm = $tpmObj.SpecVersion.Split(',')[0].Trim()
} catch {
    $data.tpm = "none"
    $issueList.Add("NO_TPM")
}

# KB5025885 staging tracker - AvailableUpdates bitmask written by Windows Update
$sbReg = "HKLM:\SYSTEM\CurrentControlSet\Control\SecureBoot"
$avRaw = (Get-ItemProperty -Path $sbReg -Name AvailableUpdates -ErrorAction SilentlyContinue).AvailableUpdates
if ($null -ne $avRaw) {
    $data.avUpd = ("0x{0:X4}" -f [int]$avRaw)
} else {
    $data.avUpd = "missing"
    $issueList.Add("NO_AVUPD_KEY")
}

# BitLocker status on C:
try {
    $vol     = Get-CimInstance -Namespace root/cimv2/Security/MicrosoftVolumeEncryption `
                   -ClassName Win32_EncryptableVolume `
                   -Filter "DriveLetter='C:'" -ErrorAction Stop
    $data.bl = @("Off", "On", "Paused")[$vol.ProtectionStatus]
} catch {
    $data.bl = "err"
}

# BitLocker recovery key presence check
try {
    $kp      = (Get-BitLockerVolume C: -ErrorAction Stop).KeyProtector |
                   Where-Object { $_.KeyProtectorType -eq 'RecoveryPassword' }
    $data.rk = if ($kp) { "present" } else { "missing" }
    if ($data.rk -eq "missing") { $issueList.Add("BL_NOKEY") }
} catch {
    $data.rk = "err"
}

# Event 1795 last 30 days - signals OEM KEK missing in firmware (blocks cert write)
try {
    $cutoff      = (Get-Date).AddDays(-30)
    $data.ev1795 = @(Get-WinEvent -FilterHashtable @{
        LogName   = 'System'
        Id        = 1795
        StartTime = $cutoff
    } -ErrorAction SilentlyContinue).Count
    if ($data.ev1795 -gt 0) { $issueList.Add("EVT1795_OEM_KEK") }
} catch {}

$data.issues = if ($issueList.Count -gt 0) { $issueList -join "," } else { "none" }

# Truncate to 2048 chars hard limit enforced by Intune
$json = $data | ConvertTo-Json -Compress
if ($json.Length -gt 2048) { $json = $json.Substring(0, 2048) }
Write-Output $json

if ($issueList.Count -gt 0) { Exit 1 } else { Exit 0 }
