#Requires -Version 5.1
<#
.SYNOPSIS
  Удобный Wi-Fi роутер — установщик VPN (компилируется в .exe через PS2EXE)

ОБЯЗАТЕЛЬНОЕ ПРЕДУПРЕЖДЕНИЕ:
Все программное обеспечение в этом репозитории предоставляется «как есть» (AS IS)
и распространяется на ваш страх и риск. Автор не несет ответственности за
поломку роутера, потерю интернета, удаление данных, баги, уязвимости или любой
ущерб. Ошибки и баги сообщайте в Discord #bug-reports: https://discord.gg/FNbhdE6c3Y
#>
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing

$script:Lang = 'ru'
$script:L = @{}
$script:L['ru'] = @{
    Title         = 'Удобный Wi-Fi роутер — Установщик VPN'
    Disclaimer    = 'ВАЖНОЕ ПРЕДУПРЕЖДЕНИЕ'
    DisclaimerText = @'
ВНИМАНИЕ! Все программное обеспечение, опубликованное в этом репозитории на GitHub,
предоставляется «как есть» (AS IS) и распространяется на ваш страх и риск.

Автор НЕ несет ответственности за:
- поломку роутера, потерю интернета, удаление данных или конфигурации;
- некорректную работу скриптов, баги, уязвимости или последствия их использования;
- любой ущерб, причиненный оборудованию, ПО или third-сторонним сервисам.

Вы обязаны самостоятельно проверить код перед использованием.
Все ошибки, баги и предложения по улучшению сообщайте в канал #bug-reports нашего Discord-сервера:
https://discord.gg/FNbhdE6c3Y

Нажав «Я согласен», вы подтверждаете, что понимаете и принимаете эти условия.
'@
    AgreeBtn      = 'Я согласен и принимаю условия'
    CancelBtn     = 'Отмена'
    ChooseLang    = 'Выберите язык / Choose language:'
    LangRu        = 'Русский'
    LangEn        = 'English'
    FindRouter    = 'Поиск роутера в сети…'
    RouterFound   = 'Роутер найден: {0}'
    RouterAsk     = 'Адрес роутера [{0}]:'
    NoPort        = 'SSH (порт 22) закрыт на {0}. Проверьте адрес и включите SSH на роутере.'
    Login         = 'Логин SSH [{0}]:'
    Password      = 'Пароль SSH:'
    Tools         = 'Загрузка средств SSH…'
    Connecting    = 'Подключение к роутеру…'
    Connected     = 'Подключено.'
    CheckRouter   = 'Проверка роутера…'
    Model         = 'Модель: {0}'
    Firmware      = 'Прошивка: {0}'
    NoXray        = 'На роутере нет /etc/xray/xray. Установите Xray для aarch64.'
    NoJq          = 'На роутере нет /etc/xray/jq. Нужен статический jq для aarch64.'
    SubTitle      = 'Источник серверов HAPP'
    SubAsk        = 'Ссылка на подписку HAPP (или оставьте пустым для файла):'
    SubFile       = 'Путь к JSON-файлу подписки:'
    HwidAsk       = 'HWID устройства из HAPP (Настройки → О программе / Your HWID):'
    Importing     = 'Импорт серверов и удаление дублей…'
    Imported      = 'Импортировано серверов: {0}'
    NoServers     = 'В подписке не найдено подходящих серверов.'
    Prepare       = 'Подготовка файлов для роутера…'
    Upload        = 'Загрузка файлов на роутер…'
    Installing    = 'Установка VPN на роутер…'
    Switching     = 'Включение профиля HAPP и проверка туннеля…'
    Health        = 'Проверка интернета через VPN…'
    Done          = 'Готово. VPN работает.'
    Active        = 'Активный сервер: {0}'
    Profile       = 'Профиль: {0}'
    LogSaved      = 'Лог ошибки сохранён: {0}'
    PressEnter    = 'Нажмите Enter для закрытия.'
    Fail          = 'Ошибка: {0}'
    Cancelled     = 'Установка отменена.'
    Step          = 'Шаг: {0}'
    NoRepo        = 'Не найдены файлы роутера рядом с установщиком.'
    NoImport      = 'Не найден tools\import-happ.ps1.'
    BadFile       = 'Файл подписки не найден: {0}'
    UploadFail    = 'Ошибка загрузки файла: {0}'
    SuccessClose  = 'Окно закроется через 5 секунд.'
}
$script:L['en'] = @{
    Title         = 'Easy Wi-Fi Router — VPN Installer'
    Disclaimer    = 'IMPORTANT DISCLAIMER'
    DisclaimerText = @'
ATTENTION! All software published in this GitHub repository is provided "as is"
and is used at your own risk.

The author is NOT responsible for:
- router damage, internet loss, data or configuration deletion;
- incorrect script operation, bugs, vulnerabilities or consequences of their use;
- any damage caused to equipment, software or third-party services.

You are obliged to independently verify the code before use.
Report all bugs, errors and improvement suggestions in the #bug-reports channel of our Discord server:
https://discord.gg/FNbhdE6c3Y

By clicking "I Agree", you confirm that you understand and accept these terms.
'@
    AgreeBtn      = 'I Agree and Accept the Terms'
    CancelBtn     = 'Cancel'
    ChooseLang    = 'Choose language:'
    LangRu        = 'Русский'
    LangEn        = 'English'
    FindRouter    = 'Looking for router on network…'
    RouterFound   = 'Router found: {0}'
    RouterAsk     = 'Router address [{0}]:'
    NoPort        = 'SSH (port 22) is closed on {0}. Check the address and enable SSH on the router.'
    Login         = 'SSH login [{0}]:'
    Password      = 'SSH password:'
    Tools         = 'Downloading SSH tools…'
    Connecting    = 'Connecting to router…'
    Connected     = 'Connected.'
    CheckRouter   = 'Checking router…'
    Model         = 'Model: {0}'
    Firmware      = 'Firmware: {0}'
    NoXray        = '/etc/xray/xray is missing. Install Xray for aarch64.'
    NoJq          = '/etc/xray/jq is missing. A static aarch64 jq is required.'
    SubTitle      = 'HAPP server source'
    SubAsk        = 'HAPP subscription link (or leave empty for file):'
    SubFile       = 'Path to subscription JSON:'
    HwidAsk       = 'HAPP device HWID (Settings → About / Your HWID):'
    Importing     = 'Importing servers and removing duplicates…'
    Imported      = 'Imported servers: {0}'
    NoServers     = 'No supported servers found in the subscription.'
    Prepare       = 'Preparing router files…'
    Upload        = 'Uploading files to router…'
    Installing    = 'Installing VPN on router…'
    Switching     = 'Enabling HAPP profile and checking tunnel…'
    Health        = 'Checking internet through VPN…'
    Done          = 'Done. VPN is working.'
    Active        = 'Active server: {0}'
    Profile       = 'Profile: {0}'
    LogSaved      = 'Error log saved: {0}'
    PressEnter    = 'Press Enter to close.'
    Fail          = 'Error: {0}'
    Cancelled     = 'Installation cancelled.'
    Step          = 'Step: {0}'
    NoRepo        = 'Router files not found next to installer.'
    NoImport      = 'tools\import-happ.ps1 not found.'
    BadFile       = 'Subscription file not found: {0}'
    UploadFail    = 'Upload failed: {0}'
    SuccessClose  = 'This window will close in 5 seconds.'
}

function T([string]$Key) {
    if ($script:L.ContainsKey($Key)) { return $script:L[$Key] }
    return $Key
}

function Show-Disclaimer {
    $dlg = New-Object System.Windows.Forms.Form
    $dlg.Text = (T 'Disclaimer')
    $dlg.Size = New-Object System.Drawing.Size(640,520)
    $dlg.StartPosition = 'CenterScreen'
    $dlg.FormBorderStyle = 'FixedDialog'
    $dlg.MaximizeBox = $false

    $lbl = New-Object System.Windows.Forms.Label
    $lbl.Text = (T 'DisclaimerText')
    $lbl.Location = New-Object System.Drawing.Point(15,15)
    $lbl.Size = New-Object System.Drawing.Size(600,300)
    $lbl.AutoSize = $false

    $lblType = New-Object System.Windows.Forms.Label
    $lblType.Text = 'Введите AGREE для согласия / Type AGREE to agree:'
    $lblType.Location = New-Object System.Drawing.Point(15,320)
    $lblType.AutoSize = $true

    $txt = New-Object System.Windows.Forms.TextBox
    $txt.Location = New-Object System.Drawing.Point(15,340)
    $txt.Size = New-Object System.Drawing.Size(100,23)

    $chk = New-Object System.Windows.Forms.CheckBox
    $chk.Text = 'Я прочитал и соглашаюсь / I have read and agree'
    $chk.Location = New-Object System.Drawing.Point(15,380)
    $chk.AutoSize = $true
    $chk.Enabled = $false

    $btnOk = New-Object System.Windows.Forms.Button
    $btnOk.Text = (T 'AgreeBtn')
    $btnOk.Location = New-Object System.Drawing.Point(420,440)
    $btnOk.Size = New-Object System.Drawing.Size(200,35)
    $btnOk.Enabled = $false
    $btnOk.DialogResult = [System.Windows.Forms.DialogResult]::OK

    $btnCancel = New-Object System.Windows.Forms.Button
    $btnCancel.Text = (T 'CancelBtn')
    $btnCancel.Location = New-Object System.Drawing.Point(200,440)
    $btnCancel.Size = New-Object System.Drawing.Size(200,35)
    $btnCancel.DialogResult = [System.Windows.Forms.DialogResult]::Cancel

    $txt.Add_TextChanged({
        if ($txt.Text -eq 'AGREE') { $chk.Enabled = $true } else { $chk.Enabled = $false }
    })
    $chk.Add_CheckStateChanged({ if ($chk.Checked) { $btnOk.Enabled = $true } })

    $dlg.Controls.AddRange(@($lbl,$lblType,$txt,$chk,$btnOk,$btnCancel))
    $dlg.AcceptButton = $btnOk
    $dlg.CancelButton = $btnCancel

    return $dlg.ShowDialog()
}

if ((Show-Disclaimer) -ne [System.Windows.Forms.DialogResult]::OK) {
    exit 1
}

# ---------- Вспомогательные функции ----------
function Write-Log([string]$Text) {
    if ($script:RichLog -ne $null) {
        $script:RichLog.AppendText(("$Text`n"))
        $script:RichLog.ScrollToCaret()
    }
}

function Set-Step([int]$Step, [string]$Text) {
    $script:Step = $Step
    if ($script:ProgressBar -ne $null) { $script:ProgressBar.Value = $Step }
    if ($script:StepLabel -ne $null) { $script:StepLabel.Text = (T 'Step') -f $Step }
    if ($script:StatusLabel -ne $null) { $script:StatusLabel.Text = $Text }
    Write-Log $Text
}

function Get-DefaultGateway {
    try {
        $r = Get-NetRoute -DestinationPrefix '0.0.0.0/0' -ErrorAction Stop |
            Sort-Object RouteMetric | Select-Object -First 1
        if ($r -and $r.NextHop -and $r.NextHop -ne '0.0.0.0') { return $r.NextHop }
    } catch {}
    return '192.168.1.1'
}

function Test-TcpPort([string]$Host, [int]$Port, [int]$TimeoutMs = 1500) {
    $client = New-Object System.Net.Sockets.TcpClient
    try {
        $task = $client.ConnectAsync($Host, $Port)
        if ($task.Wait($TimeoutMs) -and $client.Connected) { return $true }
    } catch {}
    finally { $client.Close() }
    return $false
}

function Ensure-SshTools {
    $dir = Join-Path $env:TEMP 'router-vpn-install'
    New-Item -ItemType Directory -Force -Path $dir | Out-Null
    $base = 'https://the.earth.li/~sgtatham/putty/latest/w64'
    foreach ($name in @('plink.exe','pscp.exe')) {
        $path = Join-Path $dir $name
        if (-not (Test-Path $path) -or (Get-Item $path).Length -lt 300000) {
            Invoke-WebRequest -UseBasicParsing -Uri "$base/$name" -OutFile $path -TimeoutSec 90 | Out-Null
        }
    }
    $script:Plink = Join-Path $dir 'plink.exe'
    $script:Pscp = Join-Path $dir 'pscp.exe'
}

function Read-SecurePassword {
    $sec = Read-Host -AsSecureString (T 'Password')
    $ptr = [System.Runtime.InteropServices.Marshal]::SecureStringToBSTR($sec)
    try {
        return [System.Runtime.InteropServices.Marshal]::PtrToStringBSTR($ptr)
    } finally {
        [System.Runtime.InteropServices.Marshal]::ZeroFreeBSTR($ptr)
    }
}

function Invoke-Remote([string]$Command, [switch]$AllowFail) {
    $args = @('-ssh','-batch','-no-antispoof','-pw',$script:Password,"$script:User@$script:Router",$Command)
    $out = & $script:Plink @args 2>&1
    $code = $LASTEXITCODE
    $text = ($out | Out-String).Trim()
    $script:LastOutput = $text
    if ($code -ne 0 -and -not $AllowFail) {
        throw "Remote command failed (exit $code): $Command`n$text"
    }
    return $text
}

function Send-File([string]$Local, [string]$Remote) {
    $args = @('-batch','-pw',$script:Password,"$script:User@$script:Router`:$Remote",$Local)
    $out = & $script:Pscp @args 2>&1
    $code = $LASTEXITCODE
    $text = ($out | Out-String).Trim()
    $script:LastOutput = $text
    if ($code -ne 0) { throw ((T 'UploadFail') -f $Local) + "`n$text" }
}

function Sanitize([string]$Text) {
    if ([string]::IsNullOrEmpty($Text)) { return '' }
    $t = $Text
    $t = [regex]::Replace($t,'[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}','<uuid>')
    $t = [regex]::Replace($t,'(?i)(password|passwd|pin|token|uuid|private[_-]?key|x-hwid|hwid)\s*[:=]\s*\S+','$1=<hidden>')
    $t = [regex]::Replace($t,'vless://\S+','vless://<hidden>')
    $t = [regex]::Replace($t,'https?://\S+','<url>')
    $t = [regex]::Replace($t,'[A-Za-z0-9+/=]{40,}','<base64>')
    $t = [regex]::Replace($t,'\b(?:\d{1,3}\.){3}\d{1,3}\b','<ip>')
    return $t
}

function Write-ErrorLog([string]$Message) {
    $desktop = [Environment]::GetFolderPath('Desktop')
    if ([string]::IsNullOrWhiteSpace($desktop)) { $desktop = $env:USERPROFILE }
    $path = Join-Path $desktop ("vpn-install-error-" + (Get-Date -Format 'yyyyMMdd-HHmmss') + ".log")
    $lines = @()
    $lines.Add('Easy Wi-Fi Router — error log')
    $lines.Add('Time: ' + (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'))
    $lines.Add('Step: ' + $script:Step)
    $lines.Add('Router: ' + (Sanitize $script:Router))
    $lines.Add('User: ' + $script:User)
    $lines.Add('')
    $lines.Add('Error:')
    $lines.Add((Sanitize $Message))
    $lines.Add('')
    $lines.Add('Log:')
    foreach ($l in $script:LogLines) { $lines.Add((Sanitize $l)) }
    $lines.Add('')
    $lines.Add('Last router output:')
    $lines.Add((Sanitize $script:LastOutput))
    $lines.Add('')
    $lines.Add('This file is sanitized. It contains no password, UUID, private key, PIN or subscription URL.')
    [IO.File]::WriteAllText($path, ($lines -join "`r`n"), (New-Object System.Text.UTF8Encoding($false)))
    return $path
}

# ---------- GUI ----------
$form = New-Object System.Windows.Forms.Form
$form.Text = (T 'Title')
$form.Size = New-Object System.Drawing.Size(700,520)
$form.StartPosition = 'CenterScreen'
$form.FormBorderStyle = 'FixedSingle'
$form.MaximizeBox = $false

$pnLang = New-Object System.Windows.Forms.Panel
$pnLang.Size = $form.ClientSize
$lblLang = New-Object System.Windows.Forms.Label
$lblLang.Text = (T 'ChooseLang')
$lblLang.Location = New-Object System.Drawing.Point(20,20)
$lblLang.AutoSize = $true
$btnRu = New-Object System.Windows.Forms.Button
$btnRu.Text = (T 'LangRu')
$btnRu.Location = New-Object System.Drawing.Point(20,50)
$btnRu.Size = New-Object System.Drawing.Size(120,35)
$btnEn = New-Object System.Windows.Forms.Button
$btnEn.Text = (T 'LangEn')
$btnEn.Location = New-Object System.Drawing.Point(150,50)
$btnEn.Size = New-Object System.Drawing.Size(120,35)
$pnLang.Controls.AddRange(@($lblLang,$btnRu,$btnEn))

$pnMain = New-Object System.Windows.Forms.Panel
$pnMain.Size = $form.ClientSize
$pnMain.Visible = $false

$lblStep = New-Object System.Windows.Forms.Label
$lblStep.Location = New-Object System.Drawing.Point(20,15)
$lblStep.AutoSize = $true
$lblStep.Font = New-Object System.Drawing.Font('Segoe UI',10,[System.Drawing.FontStyle]::Bold)

$lblStatus = New-Object System.Windows.Forms.Label
$lblStatus.Location = New-Object System.Drawing.Point(20,40)
$lblStatus.AutoSize = $true
$lblStatus.MaximumSize = New-Object System.Drawing.Size(640,60)

$pb = New-Object System.Windows.Forms.ProgressBar
$pb.Location = New-Object System.Drawing.Point(20,100)
$pb.Size = New-Object System.Drawing.Size(640,25)
$pb.Minimum = 0
$pb.Maximum = 100

$txtLog = New-Object System.Windows.Forms.RichTextBox
$txtLog.Location = New-Object System.Drawing.Point(20,135)
$txtLog.Size = New-Object System.Drawing.Size(640,240)
$txtLog.ReadOnly = $true
$txtLog.BackColor = [System.Drawing.Color]::WhiteSmoke
$txtLog.Multiline = $true
$txtLog.ScrollBars = 'Both'

$pnMain.Controls.AddRange(@($lblStep,$lblStatus,$pb,$txtLog))
$script:StepLabel = $lblStep
$script:StatusLabel = $lblStatus
$script:ProgressBar = $pb
$script:RichLog = $txtLog

$form.Controls.Add($pnLang)
$form.Controls.Add($pnMain)

$btnRu.Add_Click({
    $script:Lang = 'ru'
    $pnLang.Visible = $false
    $pnMain.Visible = $true
    $form.Text = (T 'Title')
    Start-Installer
})

$btnEn.Add_Click({
    $script:Lang = 'en'
    $pnLang.Visible = $false
    $pnMain.Visible = $true
    $form.Text = (T 'Title')
    Start-Installer
})

function Start-Installer {
    try {
        Set-Step 5 (T 'FindRouter')
        $gw = Get-DefaultGateway
        $script:Router = $gw
        if (-not (Test-TcpPort -Host $gw -Port 22)) {
            throw ((T 'NoPort') -f $gw)
        }
        Write-Log ((T 'RouterFound') -f $gw)

        Set-Step 15 (T 'Tools')
        Ensure-SshTools

        # Диалог учётных данных
        $loginDlg = New-Object System.Windows.Forms.Form
        $loginDlg.Text = (T 'Title')
        $loginDlg.Size = New-Object System.Drawing.Size(400,300)
        $loginDlg.StartPosition = 'CenterScreen'
        $loginDlg.FormBorderStyle = 'FixedDialog'
        $loginDlg.MaximizeBox = $false

        $lblRouter = New-Object System.Windows.Forms.Label
        $lblRouter.Text = (T 'RouterAsk') -f $script:Router
        $lblRouter.Location = New-Object System.Drawing.Point(20,20)
        $lblRouter.AutoSize = $true
        $txtRouter = New-Object System.Windows.Forms.TextBox
        $txtRouter.Text = $script:Router
        $txtRouter.Location = New-Object System.Drawing.Point(20,40)
        $txtRouter.Size = New-Object System.Drawing.Size(340,23)

        $lblUser = New-Object System.Windows.Forms.Label
        $lblUser.Text = (T 'Login') -f $script:User
        $lblUser.Location = New-Object System.Drawing.Point(20,75)
        $lblUser.AutoSize = $true
        $txtUser = New-Object System.Windows.Forms.TextBox
        $txtUser.Text = $script:User
        $txtUser.Location = New-Object System.Drawing.Point(20,95)
        $txtUser.Size = New-Object System.Drawing.Size(340,23)

        $lblPass = New-Object System.Windows.Forms.Label
        $lblPass.Text = (T 'Password')
        $lblPass.Location = New-Object System.Drawing.Point(20,130)
        $lblPass.AutoSize = $true
        $txtPass = New-Object System.Windows.Forms.TextBox
        $txtPass.PasswordChar = '*'
        $txtPass.Location = New-Object System.Drawing.Point(20,150)
        $txtPass.Size = New-Object System.Drawing.Size(340,23)

        $btnOk = New-Object System.Windows.Forms.Button
        $btnOk.Text = 'OK'
        $btnOk.Location = New-Object System.Drawing.Point(240,190)
        $btnOk.Size = New-Object System.Drawing.Size(100,30)
        $btnOk.DialogResult = [System.Windows.Forms.DialogResult]::OK
        $loginDlg.AcceptButton = $btnOk
        $loginDlg.Controls.AddRange(@($lblRouter,$txtRouter,$lblUser,$txtUser,$lblPass,$txtPass,$btnOk))

        if ($loginDlg.ShowDialog() -ne [System.Windows.Forms.DialogResult]::OK) {
            Write-Log (T 'Cancelled')
            $form.Close()
            return
        }
        $script:Router = $txtRouter.Text
        $script:User = $txtUser.Text
        $script:Password = $txtPass.Text

        Set-Step 25 (T 'Connecting')
        $out = & $script:Plink -ssh -batch -no-antispoof -pw $script:Password "$script:User@$script:Router" 'echo CONNECTED' 2>&1
        if ($out -notmatch 'CONNECTED') { throw "SSH connection failed.`n$out" }
        Write-Log (T 'Connected')

        Set-Step 30 (T 'CheckRouter')
        $model = (Invoke-Remote 'cat /tmp/sysinfo/model 2>/dev/null || uname -m').Trim()
        $fw = (Invoke-Remote "sed -n \"s/^DISTRIB_DESCRIPTION='\\(.*\\)'/\\1/p\" /etc/openwrt_release 2>/dev/null | head -n 1").Trim()
        if (-not $fw) { $fw = (Invoke-Remote 'uname -r').Trim() }
        Write-Log ((T 'Model') -f $model)
        Write-Log ((T 'Firmware') -f $fw)
        $hxray = (Invoke-Remote '[ -x /etc/xray/xray ] && echo YES || echo NO').Trim()
        if ($hxray -ne 'YES') { throw (T 'NoXray') }
        $hjq = (Invoke-Remote '[ -x /etc/xray/jq ] && echo YES || echo NO').Trim()
        if ($hjq -ne 'YES') { throw (T 'NoJq') }

        Set-Step 35 (T 'SubTitle')
        $subDlg = New-Object System.Windows.Forms.Form
        $subDlg.Text = (T 'SubTitle')
        $subDlg.Size = New-Object System.Drawing.Size(500,350)
        $subDlg.StartPosition = 'CenterScreen'
        $subDlg.FormBorderStyle = 'FixedDialog'
        $subDlg.MaximizeBox = $false

        $lblSub = New-Object System.Windows.Forms.Label
        $lblSub.Text = (T 'SubAsk')
        $lblSub.Location = New-Object System.Drawing.Point(20,20)
        $lblSub.AutoSize = $true
        $txtUrl = New-Object System.Windows.Forms.TextBox
        $txtUrl.Location = New-Object System.Drawing.Point(20,45)
        $txtUrl.Size = New-Object System.Drawing.Size(440,23)

        $lblFile = New-Object System.Windows.Forms.Label
        $lblFile.Text = (T 'SubFile')
        $lblFile.Location = New-Object System.Drawing.Point(20,80)
        $lblFile.AutoSize = $true
        $txtFile = New-Object System.Windows.Forms.TextBox
        $txtFile.Location = New-Object System.Drawing.Point(20,105)
        $txtFile.Size = New-Object System.Drawing.Size(440,23)

        $lblHwid = New-Object System.Windows.Forms.Label
        $lblHwid.Text = (T 'HwidAsk')
        $lblHwid.Location = New-Object System.Drawing.Point(20,140)
        $lblHwid.AutoSize = $true
        $txtHwid = New-Object System.Windows.Forms.TextBox
        $txtHwid.Location = New-Object System.Drawing.Point(20,165)
        $txtHwid.Size = New-Object System.Drawing.Size(440,23)

        $btnOk2 = New-Object System.Windows.Forms.Button
        $btnOk2.Text = 'OK'
        $btnOk2.Location = New-Object System.Drawing.Point(360,210)
        $btnOk2.Size = New-Object System.Drawing.Size(100,30)
        $subDlg.AcceptButton = $btnOk2
        $subDlg.Controls.AddRange(@($lblSub,$txtUrl,$lblFile,$txtFile,$lblHwid,$txtHwid,$btnOk2))

        if ($subDlg.ShowDialog() -ne [System.Windows.Forms.DialogResult]::OK) {
            Write-Log (T 'Cancelled')
            $form.Close()
            return
        }
        $script:SubUrl = $txtUrl.Text.Trim()
        $script:SubFile = $txtFile.Text.Trim().Trim('"')
        $script:Hwid = $txtHwid.Text.Trim()

        Set-Step 38 (T 'Importing')
        $repoRoot = Split-Path -Parent $PSScriptRoot
        $importScript = Join-Path $repoRoot 'tools\import-happ.ps1'
        $buildDir = Join-Path $repoRoot 'build'
        New-Item -ItemType Directory -Force -Path $buildDir | Out-Null

        if (-not (Test-Path $importScript)) { throw (T 'NoImport') }

        if ($script:SubUrl) {
            if (-not $script:Hwid) { throw (T 'Cancelled') }
            & $importScript -Url $script:SubUrl -Hwid $script:Hwid -AutoCount $script:AutoCount -Name 'HAPP · серверы · авто 24' | Out-Host
        } elseif ($script:SubFile) {
            if (-not (Test-Path $script:SubFile)) { throw ((T 'BadFile') -f $script:SubFile) }
            & $importScript -SourceFile $script:SubFile -AutoCount $script:AutoCount -Name 'HAPP · серверы · авто 24' | Out-Host
        } else {
            throw (T 'Cancelled')
        }

        $profilePath = Join-Path $buildDir 'profile-happ.json'
        $manifestPath = Join-Path $buildDir 'manifest-happ.json'
        if (-not (Test-Path $profilePath)) { throw (T 'NoServers') }
        $prof = [IO.File]::ReadAllText($profilePath,[Text.Encoding]::UTF8) | ConvertFrom-Json
        $cnt = @($prof.outbounds | Where-Object { $_.protocol -notin @('freedom','blackhole') }).Count
        Write-Log ((T 'Imported') -f $cnt)

        Set-Step 60 (T 'Upload')
        $routerDir = Join-Path $repoRoot 'router'
        $payload = Join-Path $env:TEMP ('vpn-payload-' + [guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Force -Path $payload | Out-Null
        $files = @(
            @{From=(Join-Path $routerDir 'build_config6.sh');To='build_config6.sh'},
            @{From=(Join-Path $routerDir 'switch_profile.sh');To='switch_profile.sh'},
            @{From=(Join-Path $routerDir 'ping_servers.sh');To='ping_servers.sh'},
            @{From=(Join-Path $routerDir 'watchdog.sh');To='watchdog.sh'},
            @{From=(Join-Path $routerDir 'speed_guard.sh');To='speed_guard.sh'},
            @{From=(Join-Path $routerDir 'block_services.sh');To='block_services.sh'},
            @{From=(Join-Path $routerDir 'apply_devices.sh');To='apply_devices.sh'},
            @{From=(Join-Path $routerDir 'devices.sh');To='devices.sh'},
            @{From=(Join-Path $routerDir 'vpn-api');To='vpn-api'},
            @{From=(Join-Path $routerDir 'vpn.html');To='vpn.html'},
            @{From=$profilePath;To='profile6.json'},
            @{From=$manifestPath;To='manifest-happ.json'}
        )
        foreach ($f in $files) {
            if (-not (Test-Path $f.From)) { throw ("Missing: " + $f.From) }
            Copy-Item $f.From -Destination (Join-Path $payload $f.To) -Force
        }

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
        [IO.File]::WriteAllText((Join-Path $payload 'rc.local.append'), $rc, (New-Object System.Text.UTF8Encoding($false)))

        $install = @'
#!/bin/sh
set -e
BASE=/tmp/vpn-install
TS=$(date +%s)
BK=/tmp/vpn-backup-$TS
mkdir -p "$BK" /etc/xray/profiles /www/cgi-bin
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
cp "$BASE/profile6.names.json" /etc/xray/profiles/profile6.names.json 2>/dev/null || true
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
        [IO.File]::WriteAllText((Join-Path $payload 'install.sh'), $install, (New-Object System.Text.UTF8Encoding($false)))

        Invoke-Remote 'rm -rf /tmp/vpn-install; mkdir -p /tmp/vpn-install' | Out-Null
        foreach ($item in (Get-ChildItem $payload -File)) {
            Send-File $item.FullName ("/tmp/vpn-install/" + $item.Name)
        }

        Set-Step 75 (T 'Installing')
        $out = Invoke-Remote 'sh /tmp/vpn-install/install.sh'
        if ($out -notmatch 'DONE') { throw "Install did not report DONE.`n$out" }

        Set-Step 90 (T 'Health')
        $health = Invoke-Remote "curl -s -o /dev/null -w '%{http_code}' --max-time 8 --interface tun0 https://www.gstatic.com/generate_204"
        if ($health -notmatch '^(200|204)$') { throw "Tunnel health failed: $health" }

        Set-Step 100 (T 'Done')
        Write-Log (T 'Done')
        Write-Log ((T 'Profile') -f 'HAPP')
        Write-Log ((T 'Active') -f 'auto')
        Write-Log ('http://' + $script:Router + '/vpn.html')

        $tmr = New-Object System.Windows.Forms.Timer
        $tmr.Interval = 5000
        $tmr.AddHandler('Tick', {
            $tmr.Stop()
            $form.Close()
        })
        $tmr.Start()

    } catch {
        $msg = $_.Exception.Message
        Write-Log ((T 'Fail') -f $msg)
        $lp = Write-ErrorLog $msg
        Write-Log ((T 'LogSaved') -f $lp)
        [System.Windows.Forms.MessageBox]::Show((T 'Fail') -f $msg, (T 'Title'), [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Error)
    }
}

[void]$form.ShowDialog()
