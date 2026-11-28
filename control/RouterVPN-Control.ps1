#Requires -Version 5.1
<#
Удобный Wi-Fi роутер — Управление подключением
Быстрое включение/выключение интернета и VPN у устройств.
#>
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing

$Router = '192.168.1.1'
$User = 'Admin'
$Key = 'C:\Users\Kaveliski\VPN\router_key'
$SshExe = Join-Path $env:WINDIR 'System32\OpenSSH\ssh.exe'

function Invoke-RouterScript([string]$Script) {
    $clean = ($Script -replace "`r", "").TrimEnd() + "`n#"
    return $clean | & $SshExe -i $Key -o StrictHostKeyChecking=no -o LogLevel=ERROR -o IdentitiesOnly=yes -o BatchMode=yes -o ConnectTimeout=10 "$User@$Router" 'sh -s' 2>&1
}

$form = New-Object System.Windows.Forms.Form
$form.Text = 'Управление подключением — Удобный Wi-Fi'
$form.Size = New-Object System.Drawing.Size(500,400)
$form.StartPosition = 'CenterScreen'

$lblInfo = New-Object System.Windows.Forms.Label
$lblInfo.Location = New-Object System.Drawing.Point(20,20)
$lblInfo.AutoSize = $true
$lblInfo.Text = 'Выберите устройство и действие:'

$lstDevices = New-Object System.Windows.Forms.ListBox
$lstDevices.Location = New-Object System.Drawing.Point(20,50)
$lstDevices.Size = New-Object System.Drawing.Size(440,200)

$btnRefresh = New-Object System.Windows.Forms.Button
$btnRefresh.Text = 'Обновить список'
$btnRefresh.Location = New-Object System.Drawing.Point(20,260)
$btnRefresh.Size = New-Object System.Drawing.Size(140,30)

$btnInternetOn = New-Object System.Windows.Forms.Button
$btnInternetOn.Text = 'Интернет ВКЛ'
$btnInternetOn.Location = New-Object System.Drawing.Point(170,260)
$btnInternetOn.Size = New-Object System.Drawing.Size(100,30)
$btnInternetOn.BackColor = [System.Drawing.Color]::Green
$btnInternetOn.ForeColor = [System.Drawing.Color]::White

$btnInternetOff = New-Object System.Windows.Forms.Button
$btnInternetOff.Text = 'Интернет ВЫКЛ'
$btnInternetOff.Location = New-Object System.Drawing.Point(280,260)
$btnInternetOff.Size = New-Object System.Drawing.Size(100,30)
$btnInternetOff.BackColor = [System.Drawing.Color]::Red
$btnInternetOff.ForeColor = [System.Drawing.Color]::White

$btnVPNOn = New-Object System.Windows.Forms.Button
$btnVPNOn.Text = 'VPN ВКЛ'
$btnVPNOn.Location = New-Object System.Drawing.Point(20,300)
$btnVPNOn.Size = New-Object System.Drawing.Size(100,30)

$btnDirect = New-Object System.Windows.Forms.Button
$btnDirect.Text = 'Прямой интернет'
$btnDirect.Location = New-Object System.Drawing.Point(130,300)
$btnDirect.Size = New-Object System.Drawing.Size(100,30)

$form.Controls.AddRange(@($lblInfo,$lstDevices,$btnRefresh,$btnInternetOn,$btnInternetOff,$btnVPNOn,$btnDirect))

function Refresh-List {
    $script = @'
P=$(head -n1 /etc/xray/active_profile 2>/dev/null); [ -n "$P" ] || P=1
echo "---DEVICES---"
/etc/xray/devices.sh list
echo "---BLOCKS---"
/etc/xray/block_services.sh dev_blocks
'@
    $out = Invoke-RouterScript $script
    $lstDevices.Items.Clear()
    $inDev = $false
    $inBlock = $false
    $blocked = @{}
    foreach ($l in $out) {
        if ($l -eq '---DEVICES---') { $inDev = $true; $inBlock = $false; continue }
        if ($l -eq '---BLOCKS---') { $inDev = $false; $inBlock = $true; continue }
        if ($inDev -and $l -match '\|') {
            $p = $l -split '\|'
            $lstDevices.Items.Add("$($p[2]) ($($p[0])) — $($p[3])")
            if ($p[4] -eq 'on') { $blocked[$p[0]] = 'on' }
        }
        if ($inBlock -and $l -match '\|') {
            $p = $l -split '\|'
            $blocked[$p[0]] = $p[1]
        }
    }
    $script:blocked = $blocked
}

$btnRefresh.Add_Click({ Refresh-List })

$btnInternetOn.Add_Click({
    if ($lstDevices.SelectedIndex -eq -1) { return }
    $ip = $lstDevices.SelectedItem -replace '.*\(([^)]+)\).*', '$1'
    Invoke-RouterScript "/etc/xray/block_services.sh block_device $ip off"
    Refresh-List
})

$btnInternetOff.Add_Click({
    if ($lstDevices.SelectedIndex -eq -1) { return }
    $ip = $lstDevices.SelectedItem -replace '.*\(([^)]+)\).*', '$1'
    Invoke-RouterScript "/etc/xray/block_services.sh block_device $ip on"
    Refresh-List
})

$btnVPNOn.Add_Click({
    if ($lstDevices.SelectedIndex -eq -1) { return }
    $ip = $lstDevices.SelectedItem -replace '.*\(([^)]+)\).*', '$1'
    Invoke-RouterScript "/etc/xray/devices.sh on $ip"
    Refresh-List
})

$btnDirect.Add_Click({
    if ($lstDevices.SelectedIndex -eq -1) { return }
    $ip = $lstDevices.SelectedItem -replace '.*\(([^)]+)\).*', '$1'
    Invoke-RouterScript "/etc/xray/devices.sh off $ip"
    Refresh-List
})

Refresh-List
[void]$form.ShowDialog()
