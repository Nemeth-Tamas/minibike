param([string]$DeviceAddress, [switch]$PromptPassword)
# The OTA helper uses existing ignored include/secrets.h and remembers a successful host.
& (Join-Path $PSScriptRoot 'Upload-OTA.ps1') -DeviceAddress $DeviceAddress -PromptPassword:$PromptPassword
