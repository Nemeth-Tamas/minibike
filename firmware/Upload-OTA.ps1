param([string]$DeviceAddress)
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
    if (-not $DeviceAddress) { $DeviceAddress = Read-Host 'ESP32 IP address (router DHCP lease)' }
    if ($DeviceAddress -notmatch '^[A-Za-z0-9][A-Za-z0-9.:-]*$') { throw 'Invalid device address.' }
    $Secure = Read-Host 'Existing OTA_PASSWORD from include/secrets.h' -AsSecureString
    $Ptr = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($Secure)
    try { $env:PEDAL_OTA_PASSWORD = [Runtime.InteropServices.Marshal]::PtrToStringBSTR($Ptr) }
    finally { [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($Ptr) }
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
    Write-Host 'OTA tool completed. Verify heartbeat firmware 0.4.0, EEPROM and lifetime counter before riding.'
}
finally {
    if ($MadeConfig) { Remove-Item $Config -ErrorAction SilentlyContinue }
    $env:PEDAL_OTA_HOST = $OldHost
    $env:PEDAL_OTA_PASSWORD = $OldPassword
    Pop-Location
}
