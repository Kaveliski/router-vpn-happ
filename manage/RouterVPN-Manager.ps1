#Requires -Version 5.1
<#
Удобный Wi-Fi роутер — Менеджер роутера
Постоянное управление уже настроенным роутером (не через сайт).
Требует: SSH-ключ router_key, доступ к роутеру по SSH.
#>
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing

$Router = '192.168.1.1'
$User = 'Admin'
$Key = 'C:\Users\Kaveliski\VPN\router_key'
$SshExe = Join-Path $env:WINDIR 'System32\OpenSSH\ssh.exe'

function Invoke-RouterScript([string]$Script) {
    $clean = ($Script -replace "`r", "").TrimEnd() + "`n#"
    $out = $clean | & $SshExe -i $Key -o StrictHostKeyChecking=no -o LogLevel=ERROR -o IdentitiesOnly=yes -o BatchMode=yes -o ConnectTimeout=10 "$User@$Router" 'sh -s' 2>&1
    return $out
}

function Get-StatusData {
    $script = @'
P=$(head -n1 /etc/xray/active_profile 2>/dev/null); [ -n "$P" ] || P=1
TAG=$(sed -n '2p' /etc/xray/active_profile 2>/dev/null)
REM=$(/etc/xray/jq -r --argjson n "$P" '.[] | select(.index==$n) | .remarks' /etc/xray/profiles/manifest.json 2>/dev/null)
ST=$(cat /etc/xray/vpn_state 2>/dev/null)
CODE=$(curl -s -o /dev/null -w '%{http_code}' --max-time 4 --interface tun0 https://www.gstatic.com/generate_204 2>/dev/null)
ACT=$(/etc/xray/xray api bi -s 127.0.0.1:8080 auto 2>/dev/null | awk '/Selects:/{f=1;next} f && NF>=2 {print $2; exit}')
MODEL=$(cat /tmp/sysinfo/model 2>/dev/null)
FW=$(sed -n "s/^DISTRIB_DESCRIPTION='\\(.*\\)'/\\1/p" /etc/openwrt_release 2>/dev/null | head -n 1)
WAN=$(ip route get 1.1.1.1 2>/dev/null | awk '{for(i=1;i<=NF;i++) if($i=="src"){print $(i+1); exit}}')
UP=$(cut -d. -f1 /proc/uptime 2>/dev/null)
echo "PROFILE=$P"
echo "TAG=$TAG"
echo "REMARKS=$REM"
echo "STATE=$ST"
echo "HEALTH=$CODE"
echo "ACTIVE=$ACT"
echo "MODEL=$MODEL"
echo "FIRMWARE=$FW"
echo "WAN=$WAN"
echo "UPTIME=$UP"
echo "---DEVICES---"
/etc/xray/devices.sh list
'@
    return Invoke-RouterScript $script
}

$form = New-Object System.Windows.Forms.Form
$form.Text = 'Удобный Wi-Fi Роутер — Управление'
$form.Size = New-Object System.Drawing.Size(800,600)
$form.StartPosition = 'CenterScreen'

$lblModel = New-Object System.Windows.Forms.Label
$lblModel.Location = New-Object System.Drawing.Point(20,20)
$lblModel.AutoSize = $true
$lblModel.Font = New-Object System.Drawing.Font('Segoe UI',12,[System.Drawing.FontStyle]::Bold)

$lblStatus = New-Object System.Windows.Forms.Label
$lblStatus.Location = New-Object System.Drawing.Point(20,50)
$lblStatus.AutoSize = $true

$btnRefresh = New-Object System.Windows.Forms.Button
$btnRefresh.Text = 'Обновить'
$btnRefresh.Location = New-Object System.Drawing.Point(700,20)
$btnRefresh.Size = New-Object System.Drawing.Size(80,30)

$lstDevices = New-Object System.Windows.Forms.ListView
$lstDevices.Location = New-Object System.Drawing.Point(20,90)
$lstDevices.Size = New-Object System.Drawing.Size(740,350)
$lstDevices.View = 'Details'
$lstDevices.FullRowSelect = $true
$lstDevices.Columns.AddRange(@(
    (New-Object System.Windows.Forms.ColumnHeader -Property @{Text='Имя';Width=150}),
    (New-Object System.Windows.Forms.ColumnHeader -Property @{Text='IP';Width=120}),
    (New-Object System.Windows.Forms.ColumnHeader -Property @{Text='MAC';Width=150}),
    (New-Object System.Windows.Forms.ColumnHeader -Property @{Text='Статус';Width=100}),
    (New-Object System.Windows.Forms.ColumnHeader -Property @{Text='Интернет';Width=100})
))

$btnVPN = New-Object System.Windows.Forms.Button
$btnVPN.Text = 'VPN'
$btnVPN.Location = New-Object System.Drawing.Point(20,450)
$btnVPN.Size = New-Object System.Drawing.Size(80,30)

$btnDirect = New-Object System.Windows.Forms.Button
$btnDirect.Text = 'Напрямую'
$btnDirect.Location = New-Object System.Drawing.Point(110,450)
$btnDirect.Size = New-Object System.Drawing.Size(80,30)

$btnBlock = New-Object System.Windows.Forms.Button
$btnBlock.Text = 'Без интернета'
$btnBlock.Location = New-Object System.Drawing.Point(200,450)
$btnBlock.Size = New-Object System.Drawing.Size(100,30)
$btnBlock.BackColor = [System.Drawing.Color]::Red
$btnBlock.ForeColor = [System.Drawing.Color]::White

$btnRestore = New-Object System.Windows.Forms.Button
$btnRestore.Text = 'Вернуть интернет'
$btnRestore.Location = New-Object System.Drawing.Point(310,450)
$btnRestore.Size = New-Object System.Drawing.Size(100,30)
$btnRestore.BackColor = [System.Drawing.Color]::Green
$btnRestore.ForeColor = [System.Drawing.Color]::White

$form.Controls.AddRange(@($lblModel,$lblStatus,$btnRefresh,$lstDevices,$btnVPN,$btnDirect,$btnBlock,$btnRestore))

function Refresh-Data {
    $lines = Get-StatusData
    $map = @{}
    $devices = @()
    $inDev = $false
    foreach ($l in $lines) {
        if ($l -eq '---DEVICES---') { $inDev = $true; continue }
        if ($inDev) {
            if ($l -match '\|') { $devices += ,($l -split '\|') }
        } elseif ($l -match '^([A-Z]+)=(.*)$') {
            $map[$matches[1]] = $matches[2]
        }
    }
    $lblModel.Text = "Роутер: $($map['MODEL']) | Прошивка: $($map['FIRMWARE']) | WAN: $($map['WAN'])"
    $lblStatus.Text = "Профиль: $($map['PROFILE']) | Сервер: $($map['ACTIVE']) | Туннель: $(if($map['HEALTH'] -in @('204','200')){'OK'}else{'Нет'})"
    $lstDevices.Items.Clear()
    foreach ($d in $devices) {
        $item = New-Object System.Windows.Forms.ListViewItem($d[2])
        $item.SubItems.AddRange(@($d[0],$d[1],$d[3],$d[4]))
        $lstDevices.Items.Add($item)
    }
}

$btnRefresh.Add_Click({ Refresh-Data })

$btnVPN.Add_Click({
    if ($lstDevices.SelectedItems.Count -eq 0) { return }
    $ip = $lstDevices.SelectedItems[0].SubItems[1].Text
    $script = "/etc/xray/devices.sh on $ip"
    Invoke-RouterScript $script
    Refresh-Data
})

$btnDirect.Add_Click({
    if ($lstDevices.SelectedItems.Count -eq 0) { return }
    $ip = $lstDevices.SelectedItems[0].SubItems[1].Text
    $script = "/etc/xray/devices.sh off $ip"
    Invoke-RouterScript $script
    Refresh-Data
})

$btnBlock.Add_Click({
    if ($lstDevices.SelectedItems.Count -eq 0) { return }
    $ip = $lstDevices.SelectedItems[0].SubItems[1].Text
    $script = "/etc/xray/block_services.sh block_device $ip on"
    Invoke-RouterScript $script
    Refresh-Data
})

$btnRestore.Add_Click({
    if ($lstDevices.SelectedItems.Count -eq 0) { return }
    $ip = $lstDevices.SelectedItems[0].SubItems[1].Text
    $script = "/etc/xray/block_services.sh block_device $ip off"
    Invoke-RouterScript $script
    Refresh-Data
})

Refresh-Data
[void]$form.ShowDialog()
