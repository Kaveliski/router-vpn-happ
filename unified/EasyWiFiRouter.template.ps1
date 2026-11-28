#Requires -Version 5.1
<#
Удобный Wi-Fi роутер / Easy Wi-Fi Router — единое приложение
Сборка в один .exe: PS2EXE (build-unified.ps1)

ВАЖНО: ПО предоставляется "как есть" (AS IS), на ваш страх и риск.
Автор не несёт ответственности за ущерб. Discord: https://discord.gg/FNbhdE6c3Y
#>
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
[System.Windows.Forms.Application]::EnableVisualStyles()

$ErrorActionPreference = 'Stop'
$script:AppName = 'Удобный Wi-Fi роутер / Easy Wi-Fi Router'
$script:Version = '1.3.0'
$script:Discord = 'https://discord.gg/FNbhdE6c3Y'
$script:LogLines = New-Object System.Collections.Generic.List[string]
$script:LastOutput = ''
$script:Router = '192.168.1.1'
$script:User = 'root'
$script:Password = ''
$script:Plink = $null
$script:Pscp = $null

# Embedded payload: name -> base64
$script:EmbeddedPayload = @'
__PAYLOAD_JSON__
'@ | ConvertFrom-Json

function Add-Log([string]$Text) {
    $ts = (Get-Date).ToString('HH:mm:ss')
    $line = "[$ts] $Text"
    $script:LogLines.Add($line)
    if ($script:LogBox) {
        $script:LogBox.AppendText($line + "`r`n")
        $script:LogBox.SelectionStart = $script:LogBox.Text.Length
        $script:LogBox.ScrollToCaret()
    }
    [System.Windows.Forms.Application]::DoEvents()
}

function Sanitize([string]$Text) {
    if ([string]::IsNullOrEmpty($Text)) { return '' }
    $t = $Text
    $t = [regex]::Replace($t,'[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}','<uuid>')
    $t = [regex]::Replace($t,'(?i)(password|passwd|pin|token|private[_-]?key|x-hwid|hwid)\s*[:=]\s*\S+','$1=<hidden>')
    $t = [regex]::Replace($t,'vless://\S+','vless://<hidden>')
    $t = [regex]::Replace($t,'[A-Za-z0-9+/=]{48,}','<base64>')
    return $t
}

function Write-ErrorLog([string]$Message) {
    try {
        $desktop = [Environment]::GetFolderPath('Desktop')
        if ([string]::IsNullOrWhiteSpace($desktop)) { $desktop = $env:USERPROFILE }
        $path = Join-Path $desktop ("easy-wifi-router-error-" + (Get-Date -Format 'yyyyMMdd-HHmmss') + ".log")
        $body = @(
            'Easy Wi-Fi Router error log',
            'Time: ' + (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'),
            'Version: ' + $script:Version,
            '',
            'Error:',
            (Sanitize $Message),
            '',
            'Log:',
            ($script:LogLines | ForEach-Object { Sanitize $_ }),
            '',
            'Last output:',
            (Sanitize $script:LastOutput),
            '',
            'No password, UUID, private key, PIN, or subscription URL should be present.'
        ) -join "`r`n"
        [IO.File]::WriteAllText($path, $body, [Text.UTF8Encoding]::new($false))
        Add-Log "Лог ошибки сохранён: $path"
    } catch { Add-Log 'Не удалось сохранить лог ошибки.' }
}

function Get-DefaultGateway {
    try {
        $r = Get-NetRoute -DestinationPrefix '0.0.0.0/0' -ErrorAction Stop | Sort-Object RouteMetric | Select-Object -First 1
        if ($r -and $r.NextHop -and $r.NextHop -ne '0.0.0.0') { return $r.NextHop }
    } catch {}
    return '192.168.1.1'
}

function Test-TcpPort([string]$HostName, [int]$Port, [int]$TimeoutMs = 1500) {
    $client = New-Object System.Net.Sockets.TcpClient
    try {
        $iar = $client.BeginConnect($HostName, $Port, $null, $null)
        $ok = $iar.AsyncWaitHandle.WaitOne($TimeoutMs, $false)
        if ($ok -and $client.Connected) { $client.EndConnect($iar); return $true }
    } catch {}
    finally { try { $client.Close() } catch {} }
    return $false
}

function Ensure-SshTools {
    if ($script:Plink -and (Test-Path $script:Plink) -and $script:Pscp -and (Test-Path $script:Pscp)) { return }
    Add-Log 'Проверка SSH-инструментов (plink/pscp)...'
    $dir = Join-Path $env:TEMP 'easy-wifi-router-tools'
    New-Item -ItemType Directory -Force -Path $dir | Out-Null
    $base = 'https://the.earth.li/~sgtatham/putty/latest/w64'
    foreach ($name in @('plink.exe','pscp.exe')) {
        $path = Join-Path $dir $name
        if (-not (Test-Path $path) -or (Get-Item $path).Length -lt 300000) {
            Add-Log "Скачивание $name..."
            Invoke-WebRequest -UseBasicParsing -Uri "$base/$name" -OutFile $path -TimeoutSec 120 | Out-Null
        }
    }
    $script:Plink = Join-Path $dir 'plink.exe'
    $script:Pscp = Join-Path $dir 'pscp.exe'
}

function Get-RouterCreds([bool]$RequireConnect=$true) {
    $gw = Get-DefaultGateway
    $dlg = New-Object System.Windows.Forms.Form
    $dlg.Text = 'Подключение к роутеру'; $dlg.Size = New-Object System.Drawing.Size(430,260)
    $dlg.StartPosition = 'CenterParent'; $dlg.FormBorderStyle = 'FixedDialog'; $dlg.MaximizeBox = $false; $dlg.MinimizeBox = $false
    $l1 = New-Object System.Windows.Forms.Label; $l1.Text='Адрес роутера:'; $l1.Location='20,20'; $l1.AutoSize=$true
    $t1 = New-Object System.Windows.Forms.TextBox; $t1.Text=$script:Router; if(-not $t1.Text){$t1.Text=$gw}; $t1.Location='20,40'; $t1.Size='370,23'
    $l2 = New-Object System.Windows.Forms.Label; $l2.Text='Логин SSH:'; $l2.Location='20,70'; $l2.AutoSize=$true
    $t2 = New-Object System.Windows.Forms.TextBox; $t2.Text=$script:User; $t2.Location='20,90'; $t2.Size='370,23'
    $l3 = New-Object System.Windows.Forms.Label; $l3.Text='Пароль SSH:'; $l3.Location='20,120'; $l3.AutoSize=$true
    $t3 = New-Object System.Windows.Forms.TextBox; $t3.UseSystemPasswordChar=$true; $t3.Location='20,140'; $t3.Size='370,23'
    $ok = New-Object System.Windows.Forms.Button; $ok.Text='OK'; $ok.Location='220,180'; $ok.Size='80,30'; $ok.DialogResult=[System.Windows.Forms.DialogResult]::OK
    $cancel = New-Object System.Windows.Forms.Button; $cancel.Text='Отмена'; $cancel.Location='310,180'; $cancel.Size='80,30'; $cancel.DialogResult=[System.Windows.Forms.DialogResult]::Cancel
    $dlg.Controls.AddRange(@($l1,$t1,$l2,$t2,$l3,$t3,$ok,$cancel)); $dlg.AcceptButton=$ok; $dlg.CancelButton=$cancel
    if ($dlg.ShowDialog() -ne [System.Windows.Forms.DialogResult]::OK) { return $false }
    $script:Router = $t1.Text.Trim(); $script:User = $t2.Text.Trim(); $script:Password = $t3.Text
    if (-not $script:Router -or -not $script:User) { throw 'Нужен адрес роутера и логин.' }
    if ($RequireConnect) {
        Ensure-SshTools
        if (-not (Test-TcpPort -HostName $script:Router -Port 22)) { throw "SSH порт 22 недоступен на $($script:Router)." }
        Add-Log "Подключение к $($script:Router)..."
        $out = & $script:Plink -ssh -batch -no-antispoof -pw $script:Password "$($script:User)@$($script:Router)" 'echo CONNECTED' 2>&1
        $script:LastOutput = ($out | Out-String)
        if ($script:LastOutput -notmatch 'CONNECTED') { throw "SSH подключение не удалось.`n" + (Sanitize $script:LastOutput) }
        Add-Log 'SSH подключение установлено.'
    }
    return $true
}

function Invoke-Remote([string]$Command, [switch]$AllowFail) {
    Ensure-SshTools
    $args = @('-ssh','-batch','-no-antispoof','-pw',$script:Password,"$($script:User)@$($script:Router)",$Command)
    $out = & $script:Plink @args 2>&1
    $code = $LASTEXITCODE
    $text = ($out | Out-String).Trim()
    $script:LastOutput = $text
    if ($code -ne 0 -and -not $AllowFail) { throw "Remote command failed ($code):`n" + (Sanitize $text) }
    return $text
}

function Send-RemoteFile([string]$Local, [string]$Remote) {
    Ensure-SshTools
    $args = @('-batch','-pw',$script:Password,$Local,"$($script:User)@$($script:Router):$Remote")
    $out = & $script:Pscp @args 2>&1
    $code = $LASTEXITCODE
    $text = ($out | Out-String).Trim()
    $script:LastOutput = $text
    if ($code -ne 0) { throw "Upload failed: $Local`n" + (Sanitize $text) }
}

function Get-EmbeddedFile([string]$Name) {
    $b64 = $script:EmbeddedPayload.$Name
    if (-not $b64) { throw "Embedded file missing: $Name" }
    return [Convert]::FromBase64String([string]$b64)
}

function Write-EmbeddedToTemp([string]$Name, [string]$Dir) {
    $bytes = Get-EmbeddedFile $Name
    $path = Join-Path $Dir $Name
    [IO.File]::WriteAllBytes($path, $bytes)
    return $path
}


# ---------- Install logic ----------
function Invoke-InstallFlow {
    try {
        if (-not (Get-RouterCreds -RequireConnect $true)) { return }
        Add-Log 'Проверка роутера...'
        $model = (Invoke-Remote 'cat /tmp/sysinfo/model 2>/dev/null || uname -m').Trim()
        $fw = (Invoke-Remote "sed -n \"s/^DISTRIB_DESCRIPTION='\(.*\)'/\1/p\" /etc/openwrt_release 2>/dev/null | head -n 1").Trim()
        Add-Log "Модель: $model"
        if ($fw) { Add-Log "Прошивка: $fw" }
        $hasXray = (Invoke-Remote '[ -x /etc/xray/xray ] && echo YES || echo NO').Trim()
        $hasJq = (Invoke-Remote '[ -x /etc/xray/jq ] && echo YES || echo NO').Trim()
        if ($hasXray -ne 'YES') { throw 'На роутере не найден /etc/xray/xray.' }
        if ($hasJq -ne 'YES') { throw 'На роутере не найден /etc/xray/jq.' }

        $subDlg = New-Object System.Windows.Forms.Form
        $subDlg.Text='Источник серверов HAPP'; $subDlg.Size='560,330'; $subDlg.StartPosition='CenterParent'; $subDlg.FormBorderStyle='FixedDialog'; $subDlg.MaximizeBox=$false
        $l1=New-Object System.Windows.Forms.Label; $l1.Text='Ссылка подписки HAPP (или пусто для локального файла):'; $l1.Location='20,20'; $l1.Size='500,20'
        $tUrl=New-Object System.Windows.Forms.TextBox; $tUrl.Location='20,45'; $tUrl.Size='500,23'
        $l2=New-Object System.Windows.Forms.Label; $l2.Text='Путь к локальному JSON-файлу подписки:'; $l2.Location='20,80'; $l2.Size='500,20'
        $tFile=New-Object System.Windows.Forms.TextBox; $tFile.Location='20,105'; $tFile.Size='410,23'
        $bBrowse=New-Object System.Windows.Forms.Button; $bBrowse.Text='...'; $bBrowse.Location='440,104'; $bBrowse.Size='80,25'
        $bBrowse.Add_Click({ $o=New-Object System.Windows.Forms.OpenFileDialog; $o.Filter='JSON (*.json)|*.json|All files (*.*)|*.*'; if($o.ShowDialog() -eq 'OK'){ $tFile.Text=$o.FileName } })
        $l3=New-Object System.Windows.Forms.Label; $l3.Text='HWID из HAPP (нужен для ссылки подписки):'; $l3.Location='20,140'; $l3.Size='500,20'
        $tHwid=New-Object System.Windows.Forms.TextBox; $tHwid.Location='20,165'; $tHwid.Size='500,23'
        $ok=New-Object System.Windows.Forms.Button; $ok.Text='Импорт и установка'; $ok.Location='330,220'; $ok.Size='190,32'; $ok.DialogResult=[System.Windows.Forms.DialogResult]::OK
        $subDlg.Controls.AddRange(@($l1,$tUrl,$l2,$tFile,$bBrowse,$l3,$tHwid,$ok)); $subDlg.AcceptButton=$ok
        if ($subDlg.ShowDialog() -ne [System.Windows.Forms.DialogResult]::OK) { return }
        $subUrl=$tUrl.Text.Trim(); $subFile=$tFile.Text.Trim().Trim('"'); $hwid=$tHwid.Text.Trim()

        $work = Join-Path $env:TEMP ('easy-wifi-router-' + [guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Force -Path $work | Out-Null
        $build = Join-Path $work 'build'; New-Item -ItemType Directory -Force -Path $build | Out-Null
        $tools = Join-Path $work 'tools'; New-Item -ItemType Directory -Force -Path $tools | Out-Null
        $importPath = Write-EmbeddedToTemp 'import-happ.ps1' $tools
        $profilePath = Join-Path $build 'profile-happ.json'
        $manifestPath = Join-Path $build 'manifest-happ.json'
        $serversPath = Join-Path $build 'servers-happ.json'

        Add-Log 'Импорт серверов HAPP...'
        if ($subUrl) {
            if (-not $hwid) { throw 'Для ссылки подписки нужен HWID.' }
            & powershell -NoProfile -ExecutionPolicy Bypass -File $importPath -Url $subUrl -Hwid $hwid -OutProfile $profilePath -OutManifest $manifestPath -OutServers $serversPath -Name 'HAPP' 2>&1 | ForEach-Object { Add-Log (Sanitize ([string]$_)) }
        } elseif ($subFile) {
            if (-not (Test-Path $subFile)) { throw "Файл не найден: $subFile" }
            & powershell -NoProfile -ExecutionPolicy Bypass -File $importPath -SourceFile $subFile -OutProfile $profilePath -OutManifest $manifestPath -OutServers $serversPath -Name 'HAPP' 2>&1 | ForEach-Object { Add-Log (Sanitize ([string]$_)) }
        } else { throw 'Укажите ссылку подписки или локальный JSON-файл.' }
        if ($LASTEXITCODE -ne 0 -or -not (Test-Path $profilePath)) { throw 'Импорт не создал profile-happ.json.' }
        $prof = Get-Content $profilePath -Raw -Encoding UTF8 | ConvertFrom-Json
        $cnt = @($prof.outbounds | Where-Object { $_.protocol -notin @('freedom','blackhole') }).Count
        Add-Log "Импортировано серверов: $cnt"

        $payload = Join-Path $work 'payload'; New-Item -ItemType Directory -Force -Path $payload | Out-Null
        foreach ($n in @('build_config6.sh','switch_profile.sh','ping_servers.sh','watchdog.sh','speed_guard.sh','block_services.sh','apply_devices.sh','devices.sh','vpn-api','vpn.html')) { Write-EmbeddedToTemp $n $payload | Out-Null }
        Copy-Item $profilePath (Join-Path $payload 'profile6.json') -Force
        Copy-Item $manifestPath (Join-Path $payload 'manifest-happ.json') -Force
        $rc = @'
# ROUTER-VPN-HAPP-START
if [ ! -f /etc/xray/disabled ]; then
  rm -f /etc/xray/watchdog.pid /etc/xray/speed_guard.pid
  start-stop-daemon -S -b -x /etc/xray/xray -- -c /etc/xray/config.json
  start-stop-daemon -S -b -m -p /etc/xray/watchdog.pid -x /etc/xray/watchdog.sh
  [ -x /etc/xray/speed_guard.sh ] && start-stop-daemon -S -b -m -p /etc/xray/speed_guard.pid -x /etc/xray/speed_guard.sh
fi
# ROUTER-VPN-HAPP-END
'@
        [IO.File]::WriteAllText((Join-Path $payload 'rc.local.append'), $rc, [Text.UTF8Encoding]::new($false))
        $install = @'
#!/bin/sh
set -e
BASE=/tmp/vpn-install
TS=$(date +%s)
mkdir -p /tmp/vpn-backup-$TS /etc/xray/profiles /www/cgi-bin
for p in $(ps w | awk '/watchdog.sh/ && !/awk/ {print $1}'); do kill "$p" 2>/dev/null || true; done
for p in $(ps w | awk '/speed_guard.sh/ && !/awk/ {print $1}'); do kill "$p" 2>/dev/null || true; done
rm -f /etc/xray/watchdog.pid /etc/xray/speed_guard.pid /tmp/watchdog.lock /tmp/speed_guard.lock
for f in build_config6.sh switch_profile.sh ping_servers.sh watchdog.sh speed_guard.sh block_services.sh apply_devices.sh devices.sh vpn-api vpn.html; do
  cp "$BASE/$f" "/etc/xray/$f"
done
chmod 755 /etc/xray/build_config6.sh /etc/xray/switch_profile.sh /etc/xray/ping_servers.sh /etc/xray/watchdog.sh /etc/xray/speed_guard.sh /etc/xray/block_services.sh /etc/xray/apply_devices.sh /etc/xray/devices.sh /etc/xray/vpn-api
chmod 644 /etc/xray/vpn.html
cp /etc/xray/vpn.html /www/vpn.html
cp /etc/xray/vpn-api /www/cgi-bin/vpn-api
chmod 644 /www/vpn.html
chmod 755 /www/cgi-bin/vpn-api
cp "$BASE/profile6.json" /etc/xray/profiles/profile6.json
chmod 600 /etc/xray/profiles/profile6.json
/etc/xray/jq --slurpfile n "$BASE/manifest-happ.json" '[.[] | select(.index != 6)] + $n' /etc/xray/profiles/manifest.json > "$BASE/manifest.new" 2>/dev/null || /etc/xray/jq -s '.' "$BASE/manifest-happ.json" > "$BASE/manifest.new"
mv "$BASE/manifest.new" /etc/xray/profiles/manifest.json
chmod 600 /etc/xray/profiles/manifest.json
sed -i '/^# ROUTER-VPN-HAPP-START$/,/^# ROUTER-VPN-HAPP-END$/d' /etc/rc.local
cat "$BASE/rc.local.append" >> /etc/rc.local
/etc/xray/build_config6.sh >/dev/null 2>&1 || true
/etc/xray/switch_profile.sh 6 >/dev/null 2>&1 || true
rm -f /etc/xray/watchdog.pid /etc/xray/speed_guard.pid
start-stop-daemon -S -b -m -p /etc/xray/watchdog.pid -x /etc/xray/watchdog.sh
[ -x /etc/xray/speed_guard.sh ] && start-stop-daemon -S -b -m -p /etc/xray/speed_guard.pid -x /etc/xray/speed_guard.sh
sleep 3
CODE=$(curl -s -o /dev/null -w '%{http_code}' --max-time 8 --interface tun0 https://www.gstatic.com/generate_204 2>/dev/null)
echo "HEALTH=$CODE"
[ "$CODE" = "204" ] || [ "$CODE" = "200" ] || exit 4
echo DONE
'@
        [IO.File]::WriteAllText((Join-Path $payload 'install.sh'), $install, [Text.UTF8Encoding]::new($false))

        Add-Log 'Загрузка файлов на роутер...'
        Invoke-Remote 'rm -rf /tmp/vpn-install; mkdir -p /tmp/vpn-install' | Out-Null
        foreach ($item in Get-ChildItem $payload -File) { Send-RemoteFile $item.FullName ("/tmp/vpn-install/" + $item.Name); Add-Log "Загружен: $($item.Name)" }
        Add-Log 'Установка на роутере...'
        $out = Invoke-Remote 'sh /tmp/vpn-install/install.sh'
        Add-Log (Sanitize $out)
        if ($out -notmatch 'DONE') { throw 'Установка не завершилась успешно (нет DONE).' }
        Add-Log 'Проверка туннеля...'
        $health = Invoke-Remote "curl -s -o /dev/null -w '%{http_code}' --max-time 8 --interface tun0 https://www.gstatic.com/generate_204"
        if ($health -notmatch '^(200|204)$') { throw "Tunnel health failed: $health" }
        Add-Log "Готово. VPN работает. Панель: http://$($script:Router)/vpn.html"
        [System.Windows.Forms.MessageBox]::Show("Установка завершена.`nПанель: http://$($script:Router)/vpn.html", $script:AppName,'OK','Information') | Out-Null
    } catch {
        $msg = $_.Exception.Message
        Add-Log "ОШИБКА: $(Sanitize $msg)"
        Write-ErrorLog $msg
        [System.Windows.Forms.MessageBox]::Show("Ошибка: $(Sanitize $msg)`n`nПодробности сохранены в sanitised log на рабочем столе.", $script:AppName,'OK','Error') | Out-Null
    }
}



# ---------- Status / manage ----------
function Get-RouterStatus {
    $script = @'
P=$(head -n1 /etc/xray/active_profile 2>/dev/null); [ -n "$P" ] || P=1
TAG=$(sed -n '2p' /etc/xray/active_profile 2>/dev/null)
ST=$(cat /etc/xray/vpn_state 2>/dev/null)
CODE=$(curl -s -o /dev/null -w '%{http_code}' --max-time 4 --interface tun0 https://www.gstatic.com/generate_204 2>/dev/null)
ACT=$(/etc/xray/xray api bi -s 127.0.0.1:8080 auto 2>/dev/null | awk '/Selects:/{f=1;next} f && NF>=2 {print $2; exit}')
MODEL=$(cat /tmp/sysinfo/model 2>/dev/null)
FW=$(sed -n "s/^DISTRIB_DESCRIPTION='\(.*\)'/\1/p" /etc/openwrt_release 2>/dev/null | head -n 1)
echo "PROFILE=$P"; echo "TAG=$TAG"; echo "STATE=$ST"; echo "HEALTH=$CODE"; echo "ACTIVE=$ACT"; echo "MODEL=$MODEL"; echo "FIRMWARE=$FW"
echo "---DEVICES---"
/etc/xray/devices.sh list
echo "---BLOCKS---"
/etc/xray/block_services.sh dev_blocks
'@
    return Invoke-Remote $script
}

function Refresh-Manage {
    try {
        if (-not $script:Password) { if (-not (Get-RouterCreds -RequireConnect $true)) { return } }
        $lines = Get-RouterStatus
        $map=@{}; $devices=@(); $blocks=@{}; $mode='meta'
        foreach ($l in $lines) {
            if ($l -eq '---DEVICES---') { $mode='dev'; continue }
            if ($l -eq '---BLOCKS---') { $mode='block'; continue }
            if ($mode -eq 'dev' -and $l -match '\|') { $devices += ,($l -split '\|') }
            elseif ($mode -eq 'block' -and $l -match '\|') { $p=$l -split '\|'; $blocks[$p[0]]=$p[1] }
            elseif ($l -match '^([A-Z]+)=(.*)$') { $map[$matches[1]]=$matches[2] }
        }
        $healthOk = $map['HEALTH'] -in @('200','204')
        $script:LblModel.Text = "Роутер: $($map['MODEL'])  |  Прошивка: $($map['FIRMWARE'])"
        $script:LblState.Text = "Профиль: $($map['PROFILE'])  |  Сервер: $($map['ACTIVE'])  |  Туннель: $(if($healthOk){'OK'}else{'НЕТ'})  |  Состояние: $($map['STATE'])"
        $script:DeviceList.Items.Clear()
        foreach ($d in $devices) {
            $ip=$d[0]; $mac=$d[1]; $name=$d[2]; $vpn=$d[3]; $inet = if($blocks.ContainsKey($ip) -and $blocks[$ip] -eq 'on'){'off'}else{'on'}
            $it = New-Object System.Windows.Forms.ListViewItem($name)
            [void]$it.SubItems.Add($ip); [void]$it.SubItems.Add($mac); [void]$it.SubItems.Add($vpn); [void]$it.SubItems.Add($inet)
            $script:DeviceList.Items.Add($it) | Out-Null
        }
        Add-Log 'Статус обновлён.'
    } catch {
        Add-Log "Ошибка статуса: $(Sanitize $_.Exception.Message)"
        Write-ErrorLog $_.Exception.Message
    }
}

function Invoke-DeviceAction([string]$Action) {
    try {
        if ($script:DeviceList.SelectedItems.Count -eq 0) { [System.Windows.Forms.MessageBox]::Show('Выберите устройство.',$script:AppName) | Out-Null; return }
        if (-not $script:Password) { if (-not (Get-RouterCreds -RequireConnect $true)) { return } }
        $ip = $script:DeviceList.SelectedItems[0].SubItems[1].Text
        switch ($Action) {
            'vpn_on'  { Invoke-Remote "/etc/xray/devices.sh on $ip" | Out-Null; Add-Log "VPN включён для $ip" }
            'vpn_off' { Invoke-Remote "/etc/xray/devices.sh off $ip" | Out-Null; Add-Log "VPN выключен для $ip" }
            'inet_off'{ Invoke-Remote "/etc/xray/block_services.sh block_device $ip on" | Out-Null; Add-Log "Интернет заблокирован для $ip" }
            'inet_on' { Invoke-Remote "/etc/xray/block_services.sh block_device $ip off" | Out-Null; Add-Log "Интернет восстановлен для $ip" }
        }
        Refresh-Manage
    } catch {
        Add-Log "Ошибка действия: $(Sanitize $_.Exception.Message)"
        Write-ErrorLog $_.Exception.Message
    }
}



# ---------- Main form ----------
$form = New-Object System.Windows.Forms.Form
$form.Text = "$($script:AppName) v$($script:Version)"
$form.Size = New-Object System.Drawing.Size(980,720)
$form.StartPosition = 'CenterScreen'
$form.BackColor = [System.Drawing.Color]::FromArgb(10,16,28)
$form.ForeColor = [System.Drawing.Color]::White

$header = New-Object System.Windows.Forms.Panel
$header.Dock = 'Top'; $header.Height = 72; $header.BackColor = [System.Drawing.Color]::FromArgb(14,22,36)
$title = New-Object System.Windows.Forms.Label
$title.Text = 'Удобный Wi-Fi роутер'; $title.Font=New-Object System.Drawing.Font('Segoe UI',20,[System.Drawing.FontStyle]::Bold)
$title.ForeColor=[System.Drawing.Color]::FromArgb(120,255,214); $title.Location='20,16'; $title.AutoSize=$true
$subtitle = New-Object System.Windows.Forms.Label
$subtitle.Text = 'Установка • Настройка • Управление • v' + $script:Version
$subtitle.Font=New-Object System.Drawing.Font('Segoe UI',9); $subtitle.ForeColor=[System.Drawing.Color]::FromArgb(170,200,230)
$subtitle.Location='360,30'; $subtitle.AutoSize=$true
$header.Controls.AddRange(@($title,$subtitle))

$tabs = New-Object System.Windows.Forms.TabControl
$tabs.Dock='Fill'; $tabs.Font=New-Object System.Drawing.Font('Segoe UI',9)

# Welcome tab
$tabWelcome = New-Object System.Windows.Forms.TabPage
$tabWelcome.Text='Приветствие'; $tabWelcome.BackColor=[System.Drawing.Color]::FromArgb(10,16,28)
$welcomeText = New-Object System.Windows.Forms.TextBox
$welcomeText.Multiline=$true; $welcomeText.ReadOnly=$true; $welcomeText.ScrollBars='Vertical'
$welcomeText.BackColor=[System.Drawing.Color]::FromArgb(18,28,45); $welcomeText.ForeColor=[System.Drawing.Color]::White
$welcomeText.Font=New-Object System.Drawing.Font('Segoe UI',10)
$welcomeText.Location='20,20'; $welcomeText.Size='920,300'
$welcomeText.Text = "Добро пожаловать в «Удобный Wi-Fi роутер / Easy Wi-Fi Router».`r`n`r`nЭто единое приложение для:`r`n• установки VPN на OpenWrt-роутер (импорт всех серверов HAPP, профиль, watchdog, speed guard);`r`n• настройки и проверки подключения;`r`n• управления устройствами: VPN/напрямую, полное включение/отключение интернета.`r`n`r`nВАЖНОЕ ПРЕДУПРЕЖДЕНИЕ / DISCLAIMER`r`nПО предоставляется «как есть» (AS IS) и используется на ваш страх и риск.`r`nАвтор НЕ несёт ответственности за поломку роутера, потерю интернета, удаление данных/конфигурации, баги, уязвимости или любой ущерб.`r`nПеред использованием проверьте код самостоятельно.`r`n`r`nБаги/ошибки/предложения: $($script:Discord)"
$chkAgree = New-Object System.Windows.Forms.CheckBox
$chkAgree.Text='Я понимаю и принимаю условия (AS IS, на свой риск)'; $chkAgree.ForeColor=[System.Drawing.Color]::FromArgb(255,220,140)
$chkAgree.Location='20,335'; $chkAgree.Size='920,30'
$lblAgree = New-Object System.Windows.Forms.Label; $lblAgree.Text='Для продолжения введите AGREE:'; $lblAgree.Location='20,375'; $lblAgree.AutoSize=$true; $lblAgree.ForeColor='White'
$txtAgree = New-Object System.Windows.Forms.TextBox; $txtAgree.Location='230,372'; $txtAgree.Size='120,23'
$btnUnlock = New-Object System.Windows.Forms.Button; $btnUnlock.Text='Подтвердить'; $btnUnlock.Location='360,370'; $btnUnlock.Size='140,28'
$btnUnlock.BackColor=[System.Drawing.Color]::FromArgb(40,120,90); $btnUnlock.ForeColor='White'; $btnUnlock.FlatStyle='Flat'
$statusAgree = New-Object System.Windows.Forms.Label; $statusAgree.Text='Функции установки/управления заблокированы до согласия.'; $statusAgree.Location='20,410'; $statusAgree.Size='900,25'; $statusAgree.ForeColor=[System.Drawing.Color]::Salmon
$tabWelcome.Controls.AddRange(@($welcomeText,$chkAgree,$lblAgree,$txtAgree,$btnUnlock,$statusAgree))

# Install tab
$tabInstall = New-Object System.Windows.Forms.TabPage; $tabInstall.Text='Установка'; $tabInstall.BackColor=[System.Drawing.Color]::FromArgb(10,16,28)
$installInfo = New-Object System.Windows.Forms.Label
$installInfo.Text='Импортирует все серверы HAPP, настраивает профиль 6, watchdog, speed_guard и панель роутера.' 
$installInfo.Location='20,20'; $installInfo.Size='920,30'; $installInfo.ForeColor='White'
$btnInstall = New-Object System.Windows.Forms.Button; $btnInstall.Text='Запустить установку'; $btnInstall.Location='20,60'; $btnInstall.Size='220,40'
$btnInstall.BackColor=[System.Drawing.Color]::FromArgb(0,170,140); $btnInstall.ForeColor='White'; $btnInstall.FlatStyle='Flat'; $btnInstall.Enabled=$false
$btnPanel = New-Object System.Windows.Forms.Button; $btnPanel.Text='Открыть панель роутера'; $btnPanel.Location='250,60'; $btnPanel.Size='220,40'; $btnPanel.Enabled=$false
$btnPanel.Add_Click({ try { Start-Process ("http://$($script:Router)/vpn.html") } catch {} })
$btnInstall.Add_Click({ Invoke-InstallFlow })
$tabInstall.Controls.AddRange(@($installInfo,$btnInstall,$btnPanel))

# Manage tab
$tabManage = New-Object System.Windows.Forms.TabPage; $tabManage.Text='Управление'; $tabManage.BackColor=[System.Drawing.Color]::FromArgb(10,16,28)
$script:LblModel = New-Object System.Windows.Forms.Label; $script:LblModel.Location='20,20'; $script:LblModel.Size='920,24'; $script:LblModel.ForeColor=[System.Drawing.Color]::FromArgb(120,255,214)
$script:LblState = New-Object System.Windows.Forms.Label; $script:LblState.Location='20,45'; $script:LblState.Size='920,24'; $script:LblState.ForeColor='White'
$btnRefresh = New-Object System.Windows.Forms.Button; $btnRefresh.Text='Обновить'; $btnRefresh.Location='20,80'; $btnRefresh.Size='120,32'; $btnRefresh.Enabled=$false
$btnRefresh.Add_Click({ Refresh-Manage })
$script:DeviceList = New-Object System.Windows.Forms.ListView
$script:DeviceList.Location='20,125'; $script:DeviceList.Size='920,300'; $script:DeviceList.View='Details'; $script:DeviceList.FullRowSelect=$true; $script:DeviceList.GridLines=$true
$script:DeviceList.BackColor=[System.Drawing.Color]::FromArgb(18,28,45); $script:DeviceList.ForeColor='White'
[void]$script:DeviceList.Columns.Add('Имя',180); [void]$script:DeviceList.Columns.Add('IP',140); [void]$script:DeviceList.Columns.Add('MAC',170); [void]$script:DeviceList.Columns.Add('VPN',80); [void]$script:DeviceList.Columns.Add('Интернет',90)
$btnVpnOn = New-Object System.Windows.Forms.Button; $btnVpnOn.Text='VPN ВКЛ'; $btnVpnOn.Location='20,440'; $btnVpnOn.Size='110,32'; $btnVpnOn.Enabled=$false; $btnVpnOn.Add_Click({ Invoke-DeviceAction 'vpn_on' })
$btnVpnOff = New-Object System.Windows.Forms.Button; $btnVpnOff.Text='Напрямую'; $btnVpnOff.Location='140,440'; $btnVpnOff.Size='110,32'; $btnVpnOff.Enabled=$false; $btnVpnOff.Add_Click({ Invoke-DeviceAction 'vpn_off' })
$btnInetOff = New-Object System.Windows.Forms.Button; $btnInetOff.Text='Интернет ВЫКЛ'; $btnInetOff.Location='260,440'; $btnInetOff.Size='130,32'; $btnInetOff.Enabled=$false; $btnInetOff.BackColor=[System.Drawing.Color]::FromArgb(150,40,40); $btnInetOff.ForeColor='White'; $btnInetOff.FlatStyle='Flat'; $btnInetOff.Add_Click({ Invoke-DeviceAction 'inet_off' })
$btnInetOn = New-Object System.Windows.Forms.Button; $btnInetOn.Text='Интернет ВКЛ'; $btnInetOn.Location='400,440'; $btnInetOn.Size='130,32'; $btnInetOn.Enabled=$false; $btnInetOn.BackColor=[System.Drawing.Color]::FromArgb(40,120,70); $btnInetOn.ForeColor='White'; $btnInetOn.FlatStyle='Flat'; $btnInetOn.Add_Click({ Invoke-DeviceAction 'inet_on' })
$tabManage.Controls.AddRange(@($script:LblModel,$script:LblState,$btnRefresh,$script:DeviceList,$btnVpnOn,$btnVpnOff,$btnInetOff,$btnInetOn))

# Log tab
$tabLog = New-Object System.Windows.Forms.TabPage; $tabLog.Text='Лог'; $tabLog.BackColor=[System.Drawing.Color]::FromArgb(10,16,28)
$script:LogBox = New-Object System.Windows.Forms.TextBox
$script:LogBox.Multiline=$true; $script:LogBox.ReadOnly=$true; $script:LogBox.ScrollBars='Both'; $script:LogBox.Dock='Fill'
$script:LogBox.BackColor=[System.Drawing.Color]::FromArgb(12,18,28); $script:LogBox.ForeColor=[System.Drawing.Color]::FromArgb(190,230,210)
$script:LogBox.Font=New-Object System.Drawing.Font('Consolas',9)
$tabLog.Controls.Add($script:LogBox)

$tabs.TabPages.AddRange(@($tabWelcome,$tabInstall,$tabManage,$tabLog))

$btnUnlock.Add_Click({
    if ($chkAgree.Checked -and $txtAgree.Text.Trim().ToUpper() -eq 'AGREE') {
        $btnInstall.Enabled=$true; $btnPanel.Enabled=$true; $btnRefresh.Enabled=$true
        $btnVpnOn.Enabled=$true; $btnVpnOff.Enabled=$true; $btnInetOff.Enabled=$true; $btnInetOn.Enabled=$true
        $statusAgree.Text='Согласие принято. Функции разблокированы.'; $statusAgree.ForeColor=[System.Drawing.Color]::LightGreen
        Add-Log 'Пользователь принял условия AS IS / own risk.'
        $tabs.SelectedTab = $tabInstall
    } else {
        [System.Windows.Forms.MessageBox]::Show('Нужно поставить галочку и ввести AGREE.',$script:AppName,'OK','Warning') | Out-Null
    }
})

$form.Controls.Add($tabs)
$form.Controls.Add($header)
Add-Log "Запуск $($script:AppName) v$($script:Version)"
Add-Log "Discord для багов/предложений: $($script:Discord)"
[void]$form.ShowDialog()

