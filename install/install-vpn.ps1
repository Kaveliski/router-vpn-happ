#Requires -Version 5.1
<#
.SYNOPSIS
  Router VPN HAPP installer.

.DESCRIPTION
  Installs the router-side VPN framework, imports a HAPP subscription on the PC,
  uploads a deduplicated Xray profile, and starts seamless auto-switching.

  The installer talks to the router over SSH with a password (plink/pscp from
  PuTTY are downloaded to %TEMP% on first run). The password is never written to
  the log or to disk.

.PARAMETER Lang
  ru or en. If omitted, the installer asks.

.PARAMETER Router
  Router IP. If omitted, the default gateway is detected.

.PARAMETER User
  SSH user. Default: Admin.

.PARAMETER SubscriptionFile
  Local HAPP/Xray JSON subscription file.

.PARAMETER SubscriptionUrl
  HAPP subscription URL. Requires -Hwid.

.PARAMETER Hwid
  HAPP device HWID (Settings -> About / Your HWID).

.PARAMETER AutoCount
  How many servers go into the leastPing auto balancer. Default: 24.
  All imported servers remain available for manual selection and speed tests.

.PARAMETER NoClose
  Keep the window open after success. Useful for debugging.

.EXAMPLE
  .\install-vpn.ps1

.EXAMPLE
  .\install-vpn.ps1 -Lang ru -SubscriptionUrl 'https://example/sub' -Hwid 'xxxxxxxx-xxxx-xxxx-xxxx-xxxxxxxxxxxx'
#>
[CmdletBinding()]
param(
    [ValidateSet('ru', 'en')]
    [string]$Lang,
    [string]$Router,
    [string]$User = 'Admin',
    [string]$SubscriptionFile,
    [string]$SubscriptionUrl,
    [string]$Hwid,
    [int]$AutoCount = 24,
    [switch]$NoClose
)

$ErrorActionPreference = 'Stop'
$script:Step = 'start'
$script:LastOutput = ''
$script:Password = ''
$script:LogLines = New-Object System.Collections.Generic.List[string]
$script:Utf8 = New-Object System.Text.UTF8Encoding($false)

# ---------------------------------------------------------------------------
# Localization
# ---------------------------------------------------------------------------
$T = @{
    ru = @{
        Title        = 'Установка VPN на роутер'
        ChooseLang   = 'Выбери язык / Choose language: 1 — Русский, 2 — English'
        LangBad      = 'Введи 1 или 2.'
        FindRouter   = 'Ищу роутер в локальной сети…'
        RouterFound  = 'Роутер найден: {0}'
        RouterAsk    = 'Адрес роутера [{0}]: '
        NoPort       = 'На {0} закрыт SSH (порт 22). Проверь, что это роутер и SSH включён.'
        Login        = 'Логин SSH [{0}]: '
        Password     = 'Пароль SSH: '
        Tools        = 'Скачиваю SSH-инструменты…'
        Connect      = 'Подключаюсь к роутеру…'
        Connected    = 'Подключение установлено.'
        CheckRouter  = 'Проверяю роутер…'
        Model        = 'Модель: {0}'
        Firmware     = 'Прошивка: {0}'
        NoXray       = 'На роутере нет /etc/xray/xray. Сначала установи Xray для aarch64.'
        NoJq         = 'На роутере нет /etc/xray/jq. Нужен статический jq для aarch64.'
        SubTitle     = 'Источник серверов HAPP'
        SubAsk       = 'Вставь ссылку подписки HAPP (Enter — указать JSON-файл): '
        SubFile      = 'Путь к JSON-файлу подписки: '
        HwidAsk      = 'HWID устройства из HAPP (Settings -> About / Your HWID): '
        Importing    = 'Разбираю подписку и удаляю дубликаты…'
        Imported     = 'Серверов импортировано: {0}'
        NoServers    = 'В подписке не найдено поддерживаемых серверов.'
        Prepare      = 'Готовлю файлы для роутера…'
        Upload       = 'Загружаю файлы на роутер…'
        Install      = 'Устанавливаю VPN на роутер…'
        Switching    = 'Включаю профиль HAPP и проверяю туннель…'
        Health       = 'Проверяю интернет через VPN…'
        Done         = 'Готово. VPN работает.'
        Active       = 'Активный сервер: {0}'
        Profile      = 'Профиль: {0}'
        LogSaved     = 'Лог ошибки сохранён: {0}'
        PressEnter   = 'Нажми Enter, чтобы закрыть окно.'
        Fail         = 'Ошибка: {0}'
        Cancelled    = 'Установка отменена.'
        Step         = 'Шаг: {0}'
        NoRepo       = 'Не найдена папка router рядом с установщиком. Скачай релиз целиком.'
        NoImport     = 'Не найден tools\import-happ.ps1. Скачай релиз целиком.'
        BadFile      = 'Файл подписки не найден: {0}'
        UploadFail   = 'Не удалось загрузить файл: {0}'
        SuccessClose = 'Окно закроется через 5 секунд.'
    }
    en = @{
        Title        = 'Router VPN installer'
        ChooseLang   = 'Choose language: 1 — Русский, 2 — English'
        LangBad      = 'Enter 1 or 2.'
        FindRouter   = 'Looking for the router on the local network…'
        RouterFound  = 'Router found: {0}'
        RouterAsk    = 'Router address [{0}]: '
        NoPort       = 'SSH (port 22) is closed on {0}. Check the address and that SSH is enabled.'
        Login        = 'SSH login [{0}]: '
        Password     = 'SSH password: '
        Tools        = 'Downloading SSH tools…'
        Connect      = 'Connecting to the router…'
        Connected    = 'Connected.'
        CheckRouter  = 'Checking the router…'
        Model        = 'Model: {0}'
        Firmware     = 'Firmware: {0}'
        NoXray       = '/etc/xray/xray is missing. Install Xray for aarch64 first.'
        NoJq         = '/etc/xray/jq is missing. A static aarch64 jq is required.'
        SubTitle     = 'HAPP server source'
        SubAsk       = 'Paste the HAPP subscription link (Enter — use a JSON file): '
        SubFile      = 'Path to the subscription JSON: '
        HwidAsk      = 'HAPP device HWID (Settings -> About / Your HWID): '
        Importing    = 'Parsing the subscription and removing duplicates…'
        Imported     = 'Imported servers: {0}'
        NoServers    = 'No supported servers found in the subscription.'
        Prepare      = 'Preparing router files…'
        Upload       = 'Uploading files to the router…'
        Install      = 'Installing the VPN on the router…'
        Switching    = 'Enabling the HAPP profile and checking the tunnel…'
        Health       = 'Checking internet through the VPN…'
        Done         = 'Done. The VPN is working.'
        Active       = 'Active server: {0}'
        Profile      = 'Profile: {0}'
        LogSaved     = 'Error log saved: {0}'
        PressEnter   = 'Press Enter to close this window.'
        Fail         = 'Error: {0}'
        Cancelled    = 'Installation cancelled.'
        Step         = 'Step: {0}'
        NoRepo       = 'The router folder was not found next to the installer. Download the full release.'
        NoImport     = 'tools\import-happ.ps1 was not found. Download the full release.'
        BadFile      = 'Subscription file not found: {0}'
        UploadFail   = 'Upload failed: {0}'
        SuccessClose = 'This window closes in 5 seconds.'
    }
}

$script:L = $T['en']

function T([string]$Key) {
    if ($script:L.ContainsKey($Key)) { return $script:L[$Key] }
    return $Key
}

function Write-Step([int]$Percent, [string]$Text) {
    $p = [Math]::Max(0, [Math]::Min(100, $Percent))
    $filled = [int][Math]::Floor($p / 5)
    $bar = ('#' * $filled) + ('-' * (20 - $filled))
    Write-Host ("[{0}] {1,3}%  {2}" -f $bar, $p, $Text)
    $script:LogLines.Add(("STEP {0}% {1}" -f $p, $Text))
}

function Read-PlainPassword {
    $sec = Read-Host -AsSecureString (T 'Password')
    $bstr = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($sec)
    try {
        return [Runtime.InteropServices.Marshal]::PtrToStringBSTR($bstr)
    } finally {
        [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($bstr)
    }
}

function Get-DefaultGateway {
    try {
        $r = Get-NetRoute -DestinationPrefix '0.0.0.0/0' -ErrorAction Stop |
            Sort-Object RouteMetric |
            Select-Object -First 1
        if ($r -and $r.NextHop -and $r.NextHop -ne '0.0.0.0') { return $r.NextHop }
    } catch {}
    try {
        $txt = (route print 0.0.0.0 2>$null | Out-String)
        $m = [regex]::Match($txt, '0\.0\.0\.0\s+0\.0\.0\.0\s+(\d{1,3}(?:\.\d{1,3}){3})')
        if ($m.Success) { return $m.Groups[1].Value }
    } catch {}
    return '192.168.1.1'
}

function Test-TcpPort([string]$HostName, [int]$Port, [int]$TimeoutMs = 1500) {
    $client = New-Object System.Net.Sockets.TcpClient
    try {
        $task = $client.ConnectAsync($HostName, $Port)
        if ($task.Wait($TimeoutMs) -and $client.Connected) { return $true }
    } catch {}
    finally { $client.Close() }
    return $false
}

function Ensure-Tools {
    $dir = Join-Path $env:TEMP 'router-vpn-install'
    New-Item -ItemType Directory -Force -Path $dir | Out-Null
    $base = 'https://the.earth.li/~sgtatham/putty/latest/w64'
    foreach ($name in @('plink.exe', 'pscp.exe')) {
        $path = Join-Path $dir $name
        if (-not (Test-Path -LiteralPath $path) -or (Get-Item -LiteralPath $path).Length -lt 300000) {
            $url = "$base/$name"
            Invoke-WebRequest -UseBasicParsing -Uri $url -OutFile $path -TimeoutSec 90
        }
        if (-not (Test-Path -LiteralPath $path)) { throw "Download failed: $name" }
    }
    $script:Plink = Join-Path $dir 'plink.exe'
    $script:Pscp = Join-Path $dir 'pscp.exe'
}

function Invoke-Remote {
    param(
        [Parameter(Mandatory = $true)][string]$Command,
        [switch]$AllowFail
    )
    $arguments = @('-ssh', '-batch', '-no-antispoof', '-pw', $script:Password, "$User@$Router", $Command)
    $out = & $script:Plink @arguments 2>&1
    $code = $LASTEXITCODE
    $text = ($out | Out-String).Trim()
    $script:LastOutput = $text
    if ($code -ne 0 -and -not $AllowFail) {
        throw "Remote command failed (exit $code): $Command`n$text"
    }
    return $text
}

function Send-RemoteFile {
    param(
        [Parameter(Mandatory = $true)][string]$LocalPath,
        [Parameter(Mandatory = $true)][string]$RemotePath
    )
    $arguments = @('-batch', '-pw', $script:Password, "$User@$Router`:$RemotePath", $LocalPath)
    $out = & $script:Pscp @arguments 2>&1
    $code = $LASTEXITCODE
    $text = ($out | Out-String).Trim()
    $script:LastOutput = $text
    if ($code -ne 0) {
        throw ((T 'UploadFail') -f $LocalPath) + "`n$text"
    }
}

function Write-Utf8NoBom([string]$Path, [string]$Text) {
    $dir = Split-Path -Parent $Path
    if ($dir -and -not (Test-Path -LiteralPath $dir)) {
        New-Item -ItemType Directory -Force -Path $dir | Out-Null
    }
    [IO.File]::WriteAllText($Path, $Text, $script:Utf8)
}

function Sanitize-Text([string]$Text) {
    if ([string]::IsNullOrEmpty($Text)) { return '' }
    $t = $Text
    $t = [regex]::Replace($t, '[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}', '<uuid>')
    $t = [regex]::Replace($t, '(?i)(password|passwd|pin|token|uuid|private[_-]?key|short[_-]?id|x-hwid|hwid)\s*[:=]\s*\S+', '$1=<hidden>')
    $t = [regex]::Replace($t, 'vless://\S+', 'vless://<hidden>')
    $t = [regex]::Replace($t, 'https?://\S+', '<url>')
    $t = [regex]::Replace($t, '[A-Za-z0-9+/=]{40,}', '<base64>')
    $t = [regex]::Replace($t, '\b(?:\d{1,3}\.){3}\d{1,3}\b', '<ip>')
    return $t
}

function Write-ErrorLog([string]$Message) {
    $desktop = [Environment]::GetFolderPath('Desktop')
    if ([string]::IsNullOrWhiteSpace($desktop)) { $desktop = $env:USERPROFILE }
    $path = Join-Path $desktop ("vpn-install-error-{0}.log" -f (Get-Date -Format 'yyyyMMdd-HHmmss'))
    $lines = New-Object System.Collections.Generic.List[string]
    $lines.Add('Router VPN HAPP installer - error log')
    $lines.Add('Time: ' + (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'))
    $lines.Add('Step: ' + $script:Step)
    $lines.Add('Windows: ' + [Environment]::OSVersion.VersionString)
    $lines.Add('PowerShell: ' + $PSVersionTable.PSVersion.ToString())
    $lines.Add('Router: ' + (Sanitize-Text $Router))
    $lines.Add('User: ' + $User)
    $lines.Add('')
    $lines.Add('Error:')
    $lines.Add((Sanitize-Text $Message))
    $lines.Add('')
    $lines.Add('Installer log:')
    foreach ($l in $script:LogLines) { $lines.Add((Sanitize-Text $l)) }
    $lines.Add('')
    $lines.Add('Last router output:')
    $lines.Add((Sanitize-Text $script:LastOutput))
    $lines.Add('')
    $lines.Add('What to send: this file is already sanitized. It contains no password, UUID, private key, PIN or subscription URL.')
    Write-Utf8NoBom -Path $path -Text ($lines -join "`r`n")
    return $path
}

# ---------------------------------------------------------------------------
# Language and router discovery
# ---------------------------------------------------------------------------
try {
    if (-not $Lang) {
        Write-Host ''
        Write-Host '  Router VPN HAPP' -ForegroundColor Cyan
        Write-Host '  ===============' -ForegroundColor Cyan
        Write-Host ''
        Write-Host '  1 - Русский'
        Write-Host '  2 - English'
        Write-Host ''
        do {
            $pick = (Read-Host 'Выбор / Choice [1/2]').Trim()
            if ($pick -eq '1') { $Lang = 'ru' }
            elseif ($pick -eq '2') { $Lang = 'en' }
            else { Write-Host (T 'LangBad') -ForegroundColor Yellow }
        } while (-not $Lang)
    }
    $script:L = $T[$Lang]

    Clear-Host
    Write-Host ('  ' + (T 'Title')) -ForegroundColor Cyan
    Write-Host ('  ' + ('=' * (T 'Title').Length)) -ForegroundColor Cyan
    Write-Host ''

    $script:Step = 'discovery'
    Write-Step 5 (T 'FindRouter')
    if (-not $Router) { $Router = Get-DefaultGateway }
    Write-Host ('  ' + ((T 'RouterFound') -f $Router)) -ForegroundColor Green
    $answer = (Read-Host ((T 'RouterAsk') -f $Router)).Trim()
    if ($answer) { $Router = $answer }

    $script:Step = 'ssh-port'
    Write-Step 10 ('SSH ' + $Router + ':22')
    if (-not (Test-TcpPort -HostName $Router -Port 22)) {
        throw ((T 'NoPort') -f $Router)
    }

    $script:Step = 'tools'
    Write-Step 15 (T 'Tools')
    Ensure-Tools

    $script:Step = 'credentials'
    Write-Step 20 ('SSH ' + $User + '@' + $Router)
    $login = (Read-Host ((T 'Login') -f $User)).Trim()
    if ($login) { $User = $login }
    $script:Password = Read-PlainPassword
    if ([string]::IsNullOrEmpty($script:Password)) { throw (T 'Cancelled') }

    $script:Step = 'connect'
    Write-Step 25 (T 'Connect')
    # First connection: accept and cache the host key. Later calls use -batch.
    $accept = 'y' | & $script:Plink -ssh -no-antispoof -pw $script:Password "$User@$Router" 'echo CONNECTED' 2>&1
    $acceptText = ($accept | Out-String).Trim()
    $script:LastOutput = $acceptText
    if ($acceptText -notmatch 'CONNECTED') {
        throw "SSH connection failed.`n$acceptText"
    }
    Write-Host ('  ' + (T 'Connected')) -ForegroundColor Green

    $script:Step = 'router-check'
    Write-Step 30 (T 'CheckRouter')
    $model = (Invoke-Remote 'cat /tmp/sysinfo/model 2>/dev/null || uname -m').Trim()
    $firmware = (Invoke-Remote "sed -n `"s/^DISTRIB_DESCRIPTION='\(.*\)'/\1/p`" /etc/openwrt_release 2>/dev/null | head -n 1").Trim()
    if (-not $firmware) { $firmware = (Invoke-Remote 'uname -r').Trim() }
    Write-Host ('  ' + ((T 'Model') -f $model))
    Write-Host ('  ' + ((T 'Firmware') -f $firmware))
    $hasXray = (Invoke-Remote '[ -x /etc/xray/xray ] && echo YES || echo NO').Trim()
    if ($hasXray -ne 'YES') { throw (T 'NoXray') }
    $hasJq = (Invoke-Remote '[ -x /etc/xray/jq ] && echo YES || echo NO').Trim()
    if ($hasJq -ne 'YES') { throw (T 'NoJq') }

    # -----------------------------------------------------------------------
    # Subscription import
    # -----------------------------------------------------------------------
    $script:Step = 'subscription'
    Write-Step 35 (T 'SubTitle')
    $repoRoot = Split-Path -Parent $PSScriptRoot
    $routerDir = Join-Path $repoRoot 'router'
    $buildDir = Join-Path $repoRoot 'build'
    $importScript = Join-Path $repoRoot 'tools\import-happ.ps1'
    if (-not (Test-Path -LiteralPath $routerDir)) { throw (T 'NoRepo') }
    if (-not (Test-Path -LiteralPath $importScript)) { throw (T 'NoImport') }

    $profilePath = Join-Path $buildDir 'profile-happ.json'
    $manifestPath = Join-Path $buildDir 'manifest-happ.json'
    $serversPath = Join-Path $buildDir 'servers-happ.json'

    if (-not (Test-Path -LiteralPath $profilePath) -or -not (Test-Path -LiteralPath $manifestPath)) {
        if (-not $SubscriptionFile -and -not $SubscriptionUrl) {
            $link = (Read-Host (T 'SubAsk')).Trim()
            if ($link) {
                $SubscriptionUrl = $link
            } else {
                $SubscriptionFile = (Read-Host (T 'SubFile')).Trim().Trim('"')
            }
        }
        if ($SubscriptionFile) {
            if (-not (Test-Path -LiteralPath $SubscriptionFile)) { throw ((T 'BadFile') -f $SubscriptionFile) }
            Write-Step 38 (T 'Importing')
            & $importScript -SourceFile $SubscriptionFile -AutoCount $AutoCount -Name 'HAPP · 72 сервера · авто 24' | Out-Host
        } else {
            if (-not $Hwid) { $Hwid = (Read-Host (T 'HwidAsk')).Trim() }
            if (-not $Hwid) { throw (T 'Cancelled') }
            Write-Step 38 (T 'Importing')
            & $importScript -Url $SubscriptionUrl -Hwid $Hwid -AutoCount $AutoCount -Name 'HAPP · 72 сервера · авто 24' | Out-Host
        }
    }

    if (-not (Test-Path -LiteralPath $profilePath)) { throw (T 'NoServers') }
    $profile = [IO.File]::ReadAllText($profilePath, [Text.Encoding]::UTF8) | ConvertFrom-Json
    $serverCount = @($profile.outbounds | Where-Object { $_.protocol -notin @('freedom', 'blackhole') }).Count
    if ($serverCount -lt 1) { throw (T 'NoServers') }
    Write-Host ('  ' + ((T 'Imported') -f $serverCount)) -ForegroundColor Green

    # Build tag -> readable name map for the panel.
    $servers = [IO.File]::ReadAllText($serversPath, [Text.Encoding]::UTF8) | ConvertFrom-Json
    $names = [ordered]@{}
    foreach ($s in $servers) { $names[[string]$s.tag] = [string]$s.name }
    $namesPath = Join-Path $buildDir 'profile6.names.json'
    Write-Utf8NoBom -Path $namesPath -Text ($names | ConvertTo-Json -Depth 5)

    # -----------------------------------------------------------------------
    # Payload
    # -----------------------------------------------------------------------
    $script:Step = 'prepare'
    Write-Step 50 (T 'Prepare')
    $payload = Join-Path $env:TEMP ('vpn-payload-' + [guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Force -Path $payload | Out-Null
    $copy = @(
        @{ From = (Join-Path $routerDir 'build_config.sh'); To = 'build_config.sh' },
        @{ From = (Join-Path $routerDir 'build_config6.sh'); To = 'build_config6.sh' },
        @{ From = (Join-Path $routerDir 'switch_profile.sh'); To = 'switch_profile.sh' },
        @{ From = (Join-Path $routerDir 'ping_servers.sh'); To = 'ping_servers.sh' },
        @{ From = (Join-Path $routerDir 'watchdog.sh'); To = 'watchdog.sh' },
        @{ From = (Join-Path $routerDir 'speed_guard.sh'); To = 'speed_guard.sh' },
        @{ From = (Join-Path $routerDir 'vpn-api'); To = 'vpn-api' },
        @{ From = (Join-Path $routerDir 'vpn.html'); To = 'vpn.html' },
        @{ From = (Join-Path $routerDir 'block_services.sh'); To = 'block_services.sh' },
        @{ From = (Join-Path $routerDir 'apply_devices.sh'); To = 'apply_devices.sh' },
        @{ From = (Join-Path $routerDir 'devices.sh'); To = 'devices.sh' },
        @{ From = $profilePath; To = 'profile6.json' },
        @{ From = $manifestPath; To = 'manifest-happ.json' },
        @{ From = $namesPath; To = 'profile6.names.json' }
    )
    foreach ($item in $copy) {
        if (-not (Test-Path -LiteralPath $item.From)) { throw ("Missing file: " + $item.From) }
        Copy-Item -LiteralPath $item.From -Destination (Join-Path $payload $item.To) -Force
    }

    $rcAppend = @'
# ROUTER-VPN-HAPP-START
if [ ! -f /etc/xray/disabled ]; then
  rm -f /etc/xray/watchdog.pid /etc/xray/speed_guard.pid
  start-stop-daemon -S -b -x /etc/xray/xray -- -c /etc/xray/config.json
  start-stop-daemon -S -b -m -p /etc/xray/watchdog.pid -x /etc/xray/watchdog.sh
  [ -x /etc/xray/speed_guard.sh ] && start-stop-daemon -S -b -m -p /etc/xray/speed_guard.pid -x /etc/xray/speed_guard.sh
fi
# ROUTER-VPN-HAPP-END
'@
    Write-Utf8NoBom -Path (Join-Path $payload 'rc.local.append') -Text ($rcAppend -replace "`r`n", "`n")

    $installScript = @'
#!/bin/sh
set -e
BASE=/tmp/vpn-install
TS=$(date +%s)
BK=/tmp/vpn-backup-$TS
mkdir -p "$BK" /etc/xray/profiles /www/cgi-bin

echo "BACKUP=$BK"
for f in config.json switch_profile.sh watchdog.sh ping_servers.sh vpn-api vpn.html rc.local; do
  [ -f "/etc/xray/$f" ] && cp "/etc/xray/$f" "$BK/" 2>/dev/null || true
done
[ -f /etc/xray/profiles/manifest.json ] && cp /etc/xray/profiles/manifest.json "$BK/" 2>/dev/null || true

# Stop the old loops. Their locks are in /tmp and are recreated on start.
for p in $(ps w | awk '/watchdog.sh/ && !/awk/ {print $1}'); do kill "$p" 2>/dev/null || true; done
for p in $(ps w | awk '/speed_guard.sh/ && !/awk/ {print $1}'); do kill "$p" 2>/dev/null || true; done
rm -f /etc/xray/watchdog.pid /etc/xray/speed_guard.pid /tmp/watchdog.lock /tmp/speed_guard.lock

# Router scripts.
for f in build_config.sh build_config6.sh switch_profile.sh ping_servers.sh watchdog.sh speed_guard.sh block_services.sh apply_devices.sh devices.sh vpn-api vpn.html; do
  cp "$BASE/$f" "/etc/xray/$f"
done
chmod 755 /etc/xray/build_config.sh /etc/xray/build_config6.sh /etc/xray/switch_profile.sh \
  /etc/xray/ping_servers.sh /etc/xray/watchdog.sh /etc/xray/speed_guard.sh \
  /etc/xray/block_services.sh /etc/xray/apply_devices.sh /etc/xray/devices.sh /etc/xray/vpn-api
chmod 644 /etc/xray/vpn.html

# Panel files are real copies on this firmware, not symlinks.
cp /etc/xray/vpn.html /www/vpn.html
cp /etc/xray/vpn-api /www/cgi-bin/vpn-api
chmod 644 /www/vpn.html
chmod 755 /www/cgi-bin/vpn-api

# HAPP profile.
cp "$BASE/profile6.json" /etc/xray/profiles/profile6.json
cp "$BASE/profile6.names.json" /etc/xray/profiles/profile6.names.json
chmod 600 /etc/xray/profiles/profile6.json /etc/xray/profiles/profile6.names.json

# Merge profile 6 into the manifest without touching profiles 1-5.
if [ -f /etc/xray/profiles/manifest.json ]; then
  /etc/xray/jq --slurpfile n "$BASE/manifest-happ.json" '[.[] | select(.index != 6)] + $n' /etc/xray/profiles/manifest.json > "$BASE/manifest.new"
else
  /etc/xray/jq -s '.' "$BASE/manifest-happ.json" > "$BASE/manifest.new"
fi
/etc/xray/jq empty "$BASE/manifest.new"
mv "$BASE/manifest.new" /etc/xray/profiles/manifest.json
chmod 600 /etc/xray/profiles/manifest.json

# Defaults. Existing device and block policy is never overwritten.
[ -f /etc/xray/devices.conf ] || printf '# IP MAC NAME STATE\n' > /etc/xray/devices.conf
[ -f /etc/xray/blocks.conf ] || printf '# service on|off\nminecraft on\nyoutube off\ntiktok off\ninstagram off\ntelegram off\n' > /etc/xray/blocks.conf
[ -f /etc/xray/panel.pin ] || awk -v s="$(date +%s)" 'BEGIN{srand(s); printf "%06d\n", int(rand()*1000000)}' > /etc/xray/panel.pin
chmod 600 /etc/xray/devices.conf /etc/xray/blocks.conf /etc/xray/panel.pin

# Startup hook in the standard OpenWrt rc.local.
RC=/etc/rc.local
[ -f "$RC" ] || { printf '#!/bin/sh\n\nexit 0\n' > "$RC"; chmod 755 "$RC"; }
sed -i '/^# ROUTER-VPN-HAPP-START$/,/^# ROUTER-VPN-HAPP-END$/d' "$RC"
cat "$BASE/rc.local.append" >> "$RC"

# Validate and switch. switch_profile.sh rolls back to the old config on failure.
BUILD=$(/etc/xray/build_config6.sh 2>&1)
case "$BUILD" in
  OK\ *) rm -f "${BUILD#OK }" ;;
  *) echo "$BUILD"; exit 3 ;;
esac
/etc/xray/switch_profile.sh 6

# Start protection and speed control.
rm -f /etc/xray/watchdog.pid /etc/xray/speed_guard.pid
start-stop-daemon -S -b -m -p /etc/xray/watchdog.pid -x /etc/xray/watchdog.sh
[ -x /etc/xray/speed_guard.sh ] && start-stop-daemon -S -b -m -p /etc/xray/speed_guard.pid -x /etc/xray/speed_guard.sh

# Final health check.
sleep 3
CODE=$(curl -s -o /dev/null -w '%{http_code}' --max-time 8 --interface tun0 https://www.gstatic.com/generate_204 2>/dev/null)
echo "HEALTH=$CODE"
[ "$CODE" = "204" ] || [ "$CODE" = "200" ] || exit 4
echo DONE
'@
    Write-Utf8NoBom -Path (Join-Path $payload 'install.sh') -Text ($installScript -replace "`r`n", "`n")

    # -----------------------------------------------------------------------
    # Upload
    # -----------------------------------------------------------------------
    $script:Step = 'upload'
    Write-Step 60 (T 'Upload')
    Invoke-Remote 'rm -rf /tmp/vpn-install; mkdir -p /tmp/vpn-install' | Out-Null
    foreach ($file in (Get-ChildItem -LiteralPath $payload -File)) {
        Send-RemoteFile -LocalPath $file.FullName -RemotePath ("/tmp/vpn-install/" + $file.Name)
    }

    # -----------------------------------------------------------------------
    # Install
    # -----------------------------------------------------------------------
    $script:Step = 'install'
    Write-Step 75 (T 'Install')
    $installOut = Invoke-Remote 'sh /tmp/vpn-install/install.sh'
    if ($installOut -notmatch 'DONE') {
        throw "Install script did not report DONE.`n$installOut"
    }

    $script:Step = 'health'
    Write-Step 90 (T 'Health')
    $health = Invoke-Remote 'curl -s -o /dev/null -w ''%{http_code}'' --max-time 8 --interface tun0 https://www.gstatic.com/generate_204'
    if ($health -notmatch '^(200|204)$') { throw "Tunnel health check failed: $health" }

    $state = Invoke-Remote '/etc/xray/jq -r ''.[] | select(.index==6) | .remarks'' /etc/xray/profiles/manifest.json 2>/dev/null; /etc/xray/xray api bi -s 127.0.0.1:8080 auto 2>/dev/null | awk ''/Selects:/{f=1;next} f && NF>=2 {print $2; exit}'''
    $stateLines = @($state -split "`r?`n" | Where-Object { $_ })
    $remarks = if ($stateLines.Count -gt 0) { $stateLines[0] } else { 'HAPP' }
    $active = if ($stateLines.Count -gt 1) { $stateLines[1] } else { 'auto' }

    Write-Step 100 (T 'Done')
    Write-Host ''
    Write-Host ('  ' + ((T 'Profile') -f $remarks)) -ForegroundColor Green
    Write-Host ('  ' + ((T 'Active') -f $active)) -ForegroundColor Green
    Write-Host ''
    Write-Host '  http://' + $Router + '/vpn.html' -ForegroundColor Cyan
    Write-Host ''
    if (-not $NoClose) {
        Write-Host ('  ' + (T 'SuccessClose')) -ForegroundColor DarkGray
        Start-Sleep -Seconds 5
    }
    exit 0
} catch {
    $msg = $_.Exception.Message
    Write-Host ''
    Write-Host ('  ' + ((T 'Fail') -f $msg)) -ForegroundColor Red
    $logPath = Write-ErrorLog $msg
    Write-Host ('  ' + ((T 'LogSaved') -f $logPath)) -ForegroundColor Yellow
    Write-Host ''
    if (-not $NoClose) {
        Read-Host (T 'PressEnter') | Out-Null
    }
    exit 1
}
