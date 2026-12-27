param([string]$DeviceAddress, [switch]$PromptPassword)
$ErrorActionPreference = 'Stop'
Push-Location $PSScriptRoot
$Config = Join-Path $PSScriptRoot 'platformio.ota.local.ini'
$MadeConfig = $false
$OldHost = $env:PEDAL_OTA_HOST
$OldPassword = $env:PEDAL_OTA_PASSWORD
try {
    if (-not (Get-Command pio -ErrorAction SilentlyContinue)) {
        throw 'Open the VS Code PlatformIO terminal first.'
    }
    if (-not (Test-Path 'include/secrets.h')) {
        throw 'Copy your existing include/secrets.h here first; do not generate new credentials.'
    }
    if (Test-Path $Config) { throw 'platformio.ota.local.ini already exists; move it aside first.' }
    $SavedHost = Join-Path $PSScriptRoot 'ota-host.local'
    if (-not $DeviceAddress -and (Test-Path $SavedHost)) {
        $DeviceAddress = (Get-Content $SavedHost -Raw).Trim()
    }
    if (-not $DeviceAddress) {
        $DeviceAddress = Read-Host 'ESP32 IP address or hostname (empty = pedal-bike-001.local)'
        if (-not $DeviceAddress) { $DeviceAddress = 'pedal-bike-001.local' }
    }
    if ($DeviceAddress -notmatch '^[A-Za-z0-9][A-Za-z0-9.:-]*$') { throw 'Invalid device address.' }
    # Normal updates reuse the local, ignored secrets header. During password
    # rotation pass -PromptPassword and enter the OLD password currently on the ESP.
    $source = Get-Content 'include/secrets.h' -Raw
    $match = [regex]::Match($source, '(?m)^\s*#\s*define\s+OTA_PASSWORD\s+"([^"\\\r\n]+)"')
    if (-not $PromptPassword -and $match.Success) {
        $env:PEDAL_OTA_PASSWORD = $match.Groups[1].Value
    } else {
        $Secure = Read-Host 'Existing OTA password currently on the ESP32' -AsSecureString
        $Ptr = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($Secure)
        try { $env:PEDAL_OTA_PASSWORD = [Runtime.InteropServices.Marshal]::PtrToStringBSTR($Ptr) }
        finally { [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($Ptr) }
    }
    if ($env:PEDAL_OTA_PASSWORD.Length -lt 12) { throw 'Existing firmware requires OTA_PASSWORD >= 12 characters.' }
    $env:PEDAL_OTA_HOST = $DeviceAddress
    $base = Get-Content 'platformio.ini' -Raw
    $ota = @'

[env:pedal_c6_ota]
extends = env:pedal_c6
upload_protocol = espota
upload_port = ${sysenv.PEDAL_OTA_HOST}
upload_flags =
    --auth=${sysenv.PEDAL_OTA_PASSWORD}
'@
    [IO.File]::WriteAllText($Config, $base + [Environment]::NewLine + $ota)
    $MadeConfig = $true
    pio run -c $Config -e pedal_c6_ota
    if ($LASTEXITCODE -ne 0) { throw 'Build failed; nothing uploaded.' }
    if ((Read-Host 'Build passed. Stop pedalling, confirm OTA upload (YES)') -cne 'YES') { return }
    pio run -c $Config -e pedal_c6_ota -t upload
    if ($LASTEXITCODE -ne 0) { throw 'OTA upload failed. Verify address, existing firmware OTA password and LAN/firewall. Do not retry blindly.' }
    [IO.File]::WriteAllText($SavedHost, $DeviceAddress)
    Write-Host 'OTA tool completed. Verify heartbeat firmware version, EEPROM and lifetime counter before riding.'
}
finally {
    if ($MadeConfig) { Remove-Item $Config -ErrorAction SilentlyContinue }
    $env:PEDAL_OTA_HOST = $OldHost
    $env:PEDAL_OTA_PASSWORD = $OldPassword
    Pop-Location
}
