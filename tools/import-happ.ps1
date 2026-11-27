<#
.SYNOPSIS
  Import a HAPP/Xray JSON subscription into a router profile.

.DESCRIPTION
  Reads a HAPP subscription (JSON array of Xray configs), extracts every
  supported proxy outbound, removes duplicate connection definitions, assigns
  stable tags, and writes a profile for the router.

  The generated profile contains VPN credentials. Keep it out of git.

.PARAMETER SourceFile
  Local subscription file (UTF-8 JSON).

.PARAMETER Url
  Subscription URL. HAPP usually requires the X-HWID header.

.PARAMETER Hwid
  Device HWID shown by HAPP (Settings -> About / Your HWID).

.PARAMETER UserAgent
  HAPP User-Agent. Default matches HAPP 4.7.x on Windows.

.PARAMETER OutProfile
  Output profile path. Default: build/profile-happ.json

.PARAMETER OutManifest
  Output manifest entry path. Default: build/manifest-happ.json

.PARAMETER OutServers
  Output sanitized server list (no UUIDs/keys). Default: build/servers-happ.json

.PARAMETER Name
  Display name for the profile.

.EXAMPLE
  .\import-happ.ps1 -Url 'https://example/sub' -Hwid 'xxxxxxxx-xxxx-xxxx-xxxx-xxxxxxxxxxxx'

.EXAMPLE
  .\import-happ.ps1 -SourceFile .\subscription.json
#>
[CmdletBinding(DefaultParameterSetName = 'File')]
param(
    [Parameter(Mandatory = $true, ParameterSetName = 'File')]
    [string]$SourceFile,

    [Parameter(Mandatory = $true, ParameterSetName = 'Url')]
    [string]$Url,

    [Parameter(Mandatory = $true, ParameterSetName = 'Url')]
    [string]$Hwid,

    [string]$UserAgent = 'Happ/4.7.2/Windows/2610301207608',
    [string]$OutProfile = '',
    [string]$OutManifest = '',
    [string]$OutServers = '',
    [string]$Name = 'HAPP · все серверы',
    [int]$AutoCount = 0
)

$ErrorActionPreference = 'Stop'

$scriptDir = $PSScriptRoot
if (-not $scriptDir) { $scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path }
if (-not $OutProfile) { $OutProfile = Join-Path $scriptDir '..\build\profile-happ.json' }
if (-not $OutManifest) { $OutManifest = Join-Path $scriptDir '..\build\manifest-happ.json' }
if (-not $OutServers) { $OutServers = Join-Path $scriptDir '..\build\servers-happ.json' }
$OutProfile = [IO.Path]::GetFullPath($OutProfile)
$OutManifest = [IO.Path]::GetFullPath($OutManifest)
$OutServers = [IO.Path]::GetFullPath($OutServers)

function Write-Utf8NoBom {
    param([string]$Path, [string]$Text)
    $dir = Split-Path -Parent $Path
    if ($dir -and -not (Test-Path -LiteralPath $dir)) {
        New-Item -ItemType Directory -Force -Path $dir | Out-Null
    }
    [IO.File]::WriteAllText($Path, $Text, (New-Object Text.UTF8Encoding($false)))
}

function Get-ProxyOutbounds {
    param($Config)
    $outbounds = @($Config.outbounds)
    return @($outbounds | Where-Object {
        $_.protocol -and $_.protocol -notin @('freedom', 'blackhole', 'dns', 'loopback', 'hysteria')
    })
}

function Get-OutboundFingerprint {
    param($Outbound)
    $copy = $Outbound.PSObject.Copy()
    $copy.PSObject.Properties.Remove('tag')
    $json = $copy | ConvertTo-Json -Depth 100 -Compress
    $sha = [Security.Cryptography.SHA256]::Create()
    try {
        $bytes = [Text.Encoding]::UTF8.GetBytes($json)
        return ([BitConverter]::ToString($sha.ComputeHash($bytes))).Replace('-', '')
    } finally {
        $sha.Dispose()
    }
}

function Get-NameScore {
    param([string]$Name)
    $score = 0.0
    if ($Name -match 'Германия') { $score += 10 }
    if ($Name -match 'Gemini') { $score += 6 }
    if ($Name -match 'Мост') { $score += 5 }
    if ($Name -match '№\s*\d') { $score += 4 }
    if ($Name -match 'LTE') { $score += 3 }
    if ($Name -match 'Автовыбор') { $score -= 10 }
    if ($Name -match 'Резерв') { $score -= 4 }
    if ($Name -match 'Обход LTE') { $score -= 2 }
    if ($Name -match 'По очереди') { $score -= 2 }
    $score += [Math]::Min($Name.Length, 60) / 100.0
    return $score
}

function Get-ProxyEndpoint {
    param($Outbound)
    $address = ''
    $port = 0
    if ($Outbound.settings.vnext -and $Outbound.settings.vnext.Count -gt 0) {
        $address = [string]$Outbound.settings.vnext[0].address
        $port = [int]$Outbound.settings.vnext[0].port
    } elseif ($Outbound.settings.servers -and $Outbound.settings.servers.Count -gt 0) {
        $address = [string]$Outbound.settings.servers[0].address
        $port = [int]$Outbound.settings.servers[0].port
    }
    return [pscustomobject]@{ Address = $address; Port = $port }
}

function Get-NetworkInfo {
    param($Outbound)
    $network = ''
    $security = ''
    if ($Outbound.streamSettings) {
        $network = [string]$Outbound.streamSettings.network
        $security = [string]$Outbound.streamSettings.security
    }
    return [pscustomobject]@{ Network = $network; Security = $security }
}

# ---------------------------------------------------------------------------
# Load subscription
# ---------------------------------------------------------------------------
if ($PSCmdlet.ParameterSetName -eq 'File') {
    if (-not (Test-Path -LiteralPath $SourceFile)) {
        throw "Subscription file not found: $SourceFile"
    }
    $raw = [IO.File]::ReadAllText((Resolve-Path -LiteralPath $SourceFile).Path, [Text.Encoding]::UTF8)
} else {
    $headers = @{
        'User-Agent'      = $UserAgent
        'X-App-Version'   = '4.7.2'
        'X-Device-Locale' = 'RU'
        'X-Device-Os'     = 'Windows'
        'X-Device-Model'  = 'DESKTOP'
        'X-Hwid'          = $Hwid
        'X-Ver-Os'        = '11_10.0.26300'
    }
    Write-Host "Downloading subscription..."
    $resp = Invoke-WebRequest -UseBasicParsing -Uri $Url -Headers $headers -TimeoutSec 120
    $raw = [string]$resp.Content
}

$data = $raw | ConvertFrom-Json
if ($null -eq $data) { throw 'Subscription is empty or invalid JSON.' }
if ($data -isnot [array]) { $data = @($data) }

# ---------------------------------------------------------------------------
# Extract and deduplicate outbounds
# ---------------------------------------------------------------------------
$unique = [ordered]@{}
$totalConfigs = 0
$totalProxyOutbounds = 0
$skipped = 0

foreach ($config in $data) {
    $totalConfigs++
    if (-not $config.outbounds) { continue }
    $proxies = Get-ProxyOutbounds -Config $config
    foreach ($proxy in $proxies) {
        $totalProxyOutbounds++
        $fp = Get-OutboundFingerprint -Outbound $proxy
        if (-not $unique.Contains($fp)) {
            $unique[$fp] = [pscustomobject]@{
                Fingerprint = $fp
                Outbound    = $proxy
                Names       = New-Object System.Collections.Generic.List[string]
                Order       = $unique.Count
            }
        }
        $remarks = [string]$config.remarks
        if ($remarks) { $unique[$fp].Names.Add($remarks) }
    }
}

if ($unique.Count -eq 0) { throw 'No supported proxy outbounds found in the subscription.' }

# Build stable list, choose the most descriptive name for each unique connection.
$servers = New-Object System.Collections.Generic.List[object]
$nameCounts = @{}
$n = 0
foreach ($entry in $unique.Values) {
    $n++
    $bestName = ''
    $bestScore = [double]::MinValue
    foreach ($candidate in $entry.Names) {
        $score = Get-NameScore -Name $candidate
        if ($score -gt $bestScore) {
            $bestScore = $score
            $bestName = $candidate
        }
    }
    if (-not $bestName) { $bestName = "Server $n" }
    $baseName = $bestName.Trim()
    if ($nameCounts.ContainsKey($baseName)) {
        $nameCounts[$baseName]++
        $bestName = "$baseName · $($nameCounts[$baseName])"
    } else {
        $nameCounts[$baseName] = 1
    }

    $tag = ('happ-{0:D3}' -f $n)
    $outbound = $entry.Outbound
    $outbound | Add-Member -NotePropertyName tag -NotePropertyValue $tag -Force

    $endpoint = Get-ProxyEndpoint -Outbound $outbound
    $net = Get-NetworkInfo -Outbound $outbound

    $servers.Add([pscustomobject]@{
        Tag      = $tag
        Name     = $bestName
        Protocol = [string]$outbound.protocol
        Address  = $endpoint.Address
        Port     = $endpoint.Port
        Network  = $net.Network
        Security = $net.Security
        Outbound = $outbound
    })
}

$proxyTags = @($servers | ForEach-Object { $_.Tag })
if ($AutoCount -gt 0 -and $AutoCount -lt $proxyTags.Count) {
    $autoTags = @($proxyTags | Select-Object -First $AutoCount)
} else {
    $autoTags = $proxyTags
}

$direct = [ordered]@{ tag = 'direct'; protocol = 'freedom' }
$block = [ordered]@{ tag = 'block'; protocol = 'blackhole' }

$profile = [ordered]@{
    remarks   = $Name
    meta      = [ordered]@{
        source      = 'happ'
        imported_at = (Get-Date).ToUniversalTime().ToString('o')
        servers     = $servers.Count
        auto_count  = $autoTags.Count
    }
    outbounds = @($servers | ForEach-Object { $_.Outbound }) + @($direct, $block)
    routing   = [ordered]@{
        domainStrategy = 'AsIs'
        rules          = @()
        balancers      = @(
            [ordered]@{
                tag         = 'auto'
                selector    = $autoTags
                strategy    = [ordered]@{ type = 'leastPing' }
                fallbackTag = $autoTags[0]
            },
            [ordered]@{
                tag      = 'speed'
                selector = $proxyTags
                strategy = [ordered]@{ type = 'leastPing' }
            }
        )
    }
    observatory = [ordered]@{
        subjectSelector   = $autoTags
        probeUrl          = 'https://www.gstatic.com/generate_204'
        probeInterval     = '5m'
        enableConcurrency = $true
    }
}

$manifestOutbounds = @($servers | ForEach-Object {
    [ordered]@{
        tag      = $_.Tag
        protocol = $_.Protocol
        address  = $_.Address
        port     = $_.Port
        network  = $_.Network
        security = $_.Security
    }
}) + @(
    [ordered]@{ tag = 'direct'; protocol = 'freedom'; address = ''; port = ''; network = ''; security = '' },
    [ordered]@{ tag = 'block'; protocol = 'blackhole'; address = ''; port = ''; network = ''; security = '' }
)

$manifest = [ordered]@{
    index     = 6
    remarks   = $Name
    outbounds = $manifestOutbounds
    rules     = 1
}

$publicServers = @($servers | ForEach-Object {
    [ordered]@{
        n        = [int]($_.Tag -replace '^happ-', '')
        tag      = $_.Tag
        name     = $_.Name
        protocol = $_.Protocol
        address  = $_.Address
        port     = $_.Port
        network  = $_.Network
        security = $_.Security
    }
})

Write-Utf8NoBom -Path $OutProfile -Text ($profile | ConvertTo-Json -Depth 100)
Write-Utf8NoBom -Path $OutManifest -Text ($manifest | ConvertTo-Json -Depth 20)
Write-Utf8NoBom -Path $OutServers -Text ($publicServers | ConvertTo-Json -Depth 10)

Write-Host ''
Write-Host "Configs in subscription : $totalConfigs"
Write-Host "Proxy outbounds         : $totalProxyOutbounds"
Write-Host "Unique connections      : $($servers.Count)"
Write-Host "Auto balancer servers   : $($autoTags.Count)"
Write-Host "Skipped (unsupported)   : $skipped"
Write-Host "Profile                 : $OutProfile"
Write-Host "Manifest                : $OutManifest"
Write-Host "Server list             : $OutServers"
