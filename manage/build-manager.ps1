# build-manager.ps1
$ErrorActionPreference = 'Stop'
$scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path

if (-not (Get-Module -ListAvailable PS2EXE)) {
    Write-Host 'Устанавливаю PS2EXE...'
    Install-Module PS2EXE -Scope CurrentUser -Force
}
Import-Module PS2EXE

$src = Join-Path $scriptDir 'RouterVPN-Manager.ps1'
$out = Join-Path $scriptDir 'Удобный-Wi-Fi-Роутер-Менеджер.exe'

Write-Host 'Собираю .exe менеджера...'
Invoke-PS2EXE -InputFile $src -OutputFile $out -ConsoleWindow -Compress -Quiet

Write-Host "Готово: $out"
