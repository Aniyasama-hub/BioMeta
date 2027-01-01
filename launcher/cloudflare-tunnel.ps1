param(
    [string]$WorkstationHost = 'app.aniyasama.us.ci',
    [string]$TunnelName = 'biometa-workstation',
    [ValidateRange(1024, 65515)][int]$LocalPort = 7878,
    [switch]$SetupOnly,
    [switch]$NoStartWorkstation
)
# ASCII-only source for Windows PowerShell 5.1 compatibility.
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$runtimeFile = Join-Path $root 'app\results\toolbox\launcher-runtime.json'

function Find-Cloudflared {
    $cmd = Get-Command cloudflared.exe -ErrorAction SilentlyContinue
    if ($cmd) { return $cmd.Source }
    foreach ($candidate in @(
        'C:\Program Files (x86)\cloudflared\cloudflared.exe',
        'C:\Program Files\cloudflared\cloudflared.exe'
    )) {
        if (Test-Path -LiteralPath $candidate -PathType Leaf) { return $candidate }
    }
    throw 'cloudflared.exe was not found. Install cloudflared first.'
}

function Test-LocalHealth([string]$BaseUrl) {
    if (-not $BaseUrl) { return $false }
    $trimmed = $BaseUrl.TrimEnd('/')
    try {
        $resp = Invoke-WebRequest -Uri ($trimmed + '/api/health') -UseBasicParsing -TimeoutSec 3
        if ($resp.StatusCode -eq 200 -and $resp.Content -match '"app"\s*:\s*"biometa"') { return $true }
    } catch {}
    try {
        $ws = Invoke-WebRequest -Uri ($trimmed + '/workstation') -UseBasicParsing -TimeoutSec 4
        return ($ws.StatusCode -eq 200 -and $ws.Content -match 'workstation-host')
    }
    catch {
        return $false
    }
}

function Invoke-Cloudflared([string[]]$Arguments, [switch]$CaptureStdoutOnly) {
    $prev = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    try {
        if ($CaptureStdoutOnly) {
            return (& $script:cloudflared @Arguments 2>$null)
        }
        & $script:cloudflared @Arguments
    }
    finally {
        $ErrorActionPreference = $prev
    }
}

function Resolve-WorkstationOrigin {
    $existingUrl = $null
    if (Test-Path -LiteralPath $runtimeFile) {
        try {
            $rt = Get-Content -LiteralPath $runtimeFile -Raw -Encoding UTF8 | ConvertFrom-Json
            if ($rt.url) { $existingUrl = [string]$rt.url }
        } catch {}
    }
    if (Test-LocalHealth $existingUrl) { return $existingUrl.TrimEnd('/') }

    $fallback = "http://127.0.0.1:$LocalPort"
    if (Test-LocalHealth $fallback) { return $fallback }

    if ($NoStartWorkstation) {
        throw "Local biometa workstation is not responding on $fallback. Start it with Start.cmd first."
    }

    Write-Host "Starting local biometa workstation in background (port $LocalPort)..."
    $trayScript = Join-Path $root 'launcher\tray.ps1'
    $launchScript = Join-Path $root 'launch.ps1'
    if (Test-Path -LiteralPath $trayScript) {
        Start-Process -FilePath 'powershell.exe' -ArgumentList @(
            '-NoProfile', '-ExecutionPolicy', 'Bypass', '-WindowStyle', 'Hidden',
            '-File', "`"$trayScript`"", '-Port', [string]$LocalPort, '-NoBrowser'
        ) -WorkingDirectory $root | Out-Null
    }
    elseif (Test-Path -LiteralPath $launchScript) {
        Start-Process -FilePath 'powershell.exe' -ArgumentList @(
            '-NoProfile', '-ExecutionPolicy', 'Bypass', '-WindowStyle', 'Hidden',
            '-File', "`"$launchScript`"", '-Port', [string]$LocalPort, '-NoBrowser'
        ) -WorkingDirectory $root | Out-Null
    }
    else {
        throw 'Cannot locate launcher\tray.ps1 or launch.ps1.'
    }

    $deadline = (Get-Date).AddSeconds(45)
    while ((Get-Date) -lt $deadline) {
        if (Test-Path -LiteralPath $runtimeFile) {
            try {
                $rt = Get-Content -LiteralPath $runtimeFile -Raw -Encoding UTF8 | ConvertFrom-Json
                if (Test-LocalHealth ([string]$rt.url)) {
                    return ([string]$rt.url).TrimEnd('/')
                }
            } catch {}
        }
        if (Test-LocalHealth $fallback) { return $fallback }
        Start-Sleep -Milliseconds 700
    }
    throw "Timed out waiting for biometa workstation to become healthy."
}

function Resolve-TunnelId([string]$Name) {
    $raw = Invoke-Cloudflared @('tunnel', 'list', '--output', 'json') -CaptureStdoutOnly
    $json = ($raw | Out-String).Trim()
    if ($LASTEXITCODE -ne 0 -or -not $json) { return $null }
    $parsed = $json | ConvertFrom-Json
    $match = @($parsed | Where-Object {
        $_.name -eq $Name -and (-not $_.deleted_at -or [string]$_.deleted_at -like '0001-01-01*')
    }) | Select-Object -First 1
    if ($match) { return [string]$match.id }
    return $null
}

$script:cloudflared = Find-Cloudflared
$cfDir = Join-Path $HOME '.cloudflared'
$certPath = Join-Path $cfDir 'cert.pem'

if (-not (Test-Path -LiteralPath $certPath -PathType Leaf)) {
    Write-Host 'No Cloudflare origin certificate found (~/.cloudflared/cert.pem).'
    Write-Host 'Opening Cloudflare browser login - select aniyasama.us.ci when prompted...'
    Invoke-Cloudflared @('tunnel', 'login')
    if ($LASTEXITCODE -ne 0 -or -not (Test-Path -LiteralPath $certPath -PathType Leaf)) {
        throw 'Cloudflare tunnel login was not completed.'
    }
}

$tunnelId = Resolve-TunnelId $TunnelName
if (-not $tunnelId) {
    Write-Host "Creating named Cloudflare Tunnel '$TunnelName'..."
    Invoke-Cloudflared @('tunnel', 'create', $TunnelName)
    if ($LASTEXITCODE -ne 0) { throw "Failed to create tunnel '$TunnelName'." }
    $tunnelId = Resolve-TunnelId $TunnelName
    if (-not $tunnelId) { throw "Tunnel '$TunnelName' created but could not be resolved." }
}

$credsFile = Join-Path $cfDir ($tunnelId + '.json')
if (-not (Test-Path -LiteralPath $credsFile -PathType Leaf)) {
    throw "Tunnel credentials file missing: $credsFile. Recreate tunnel '$TunnelName' if needed."
}

Write-Host "Ensuring DNS CNAME route: $WorkstationHost -> tunnel $TunnelName ($tunnelId)..."
Invoke-Cloudflared @('tunnel', 'route', 'dns', '--overwrite-dns', $TunnelName, $WorkstationHost)
if ($LASTEXITCODE -ne 0) {
    Write-Warning "Automatic DNS route returned code $LASTEXITCODE. Verify your Cloudflare zone is active."
}

$originUrl = if ($SetupOnly) { "http://127.0.0.1:$LocalPort" } else { Resolve-WorkstationOrigin }
$configPath = Join-Path $cfDir 'biometa-tunnel.yml'
$yaml = @"
tunnel: $tunnelId
credentials-file: $credsFile

ingress:
  - hostname: $WorkstationHost
    service: $originUrl
    originRequest:
      noHappyEyeballs: true
  - service: http_status:404
"@
[IO.File]::WriteAllText($configPath, $yaml, [Text.UTF8Encoding]::new($false))

Write-Host ''
Write-Host "Tunnel config saved : $configPath"
Write-Host "Public workstation  : https://$WorkstationHost/workstation"
Write-Host "Local origin        : $originUrl"

if ($SetupOnly) {
    Write-Host 'SetupOnly enabled; skipping live tunnel startup.'
    exit 0
}

Write-Host 'Cloudflare Tunnel running (keep this window open, Ctrl+C to stop)...'
Invoke-Cloudflared @('tunnel', '--config', $configPath, 'run', $TunnelName)
if ($LASTEXITCODE -ne 0) { throw "cloudflared exited with code $LASTEXITCODE." }
