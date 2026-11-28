# build-unified.ps1
$ErrorActionPreference = 'Stop'
$scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path

if (-not (Get-Module -ListAvailable PS2EXE)) {
    Write-Host 'Устанавливаю PS2EXE...'
    Install-Module PS2EXE -Scope CurrentUser -Force
}
Import-Module PS2EXE

$src = Join-Path $scriptDir 'EasyWiFiRouter.ps1'
$out = Join-Path $scriptDir 'EasyWiFiRouter.exe'

Write-Host 'Собираю единое .exe приложение...'
Invoke-PS2EXE -InputFile $src -OutputFile $out -NoConsole:$false -Title 'Easy Wi-Fi Router' -Product 'Easy Wi-Fi Router' -Version '1.3.0.0' -Company 'Easy Wi-Fi Router'
Write-Host "Готово: $out"
