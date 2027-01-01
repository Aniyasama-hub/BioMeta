param(
    [string]$ProjectName = 'biometa-portal',
    [string]$Domain = 'aniyasama.us.ci',
    [switch]$OpenDomainsPage
)
# ASCII-only source for Windows PowerShell 5.1 compatibility.
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$portalDir = Join-Path $root 'portal'

if (-not (Test-Path -LiteralPath (Join-Path $portalDir 'index.html') -PathType Leaf)) {
    throw "Portal directory not found: $portalDir"
}

$npx = (Get-Command npx.cmd -ErrorAction SilentlyContinue).Source
if (-not $npx) {
    throw 'npx.cmd (Node.js) is required to deploy Cloudflare Pages via Wrangler.'
}

if (-not $env:HTTPS_PROXY) {
    $userProxy = [Environment]::GetEnvironmentVariable('HTTPS_PROXY', 'User')
    if ($userProxy) { $env:HTTPS_PROXY = $userProxy }
}

function Invoke-Npx([string[]]$Arguments, [switch]$SuppressOutput) {
    $prev = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    try {
        if ($SuppressOutput) {
            & $script:npx @Arguments 2>$null | Out-Null
        }
        else {
            & $script:npx @Arguments
        }
    }
    finally {
        $ErrorActionPreference = $prev
    }
}

$script:npx = $npx
Write-Host 'Checking Cloudflare Wrangler authentication...'
Invoke-Npx @('--yes', 'wrangler', 'whoami') -SuppressOutput
if ($LASTEXITCODE -ne 0) {
    Write-Host 'Opening browser to authorize Cloudflare Wrangler...'
    Invoke-Npx @('--yes', 'wrangler', 'login')
    if ($LASTEXITCODE -ne 0) {
        throw 'Cloudflare Wrangler login was not completed.'
    }
}

Write-Host "Ensuring Cloudflare Pages project '$ProjectName' exists..."
Invoke-Npx @('--yes', 'wrangler', 'pages', 'project', 'create', $ProjectName, '--production-branch=main')
# Exit code may be non-zero if project already exists; proceed to deploy and fail there if auth/project is truly invalid.

Write-Host "Deploying '$portalDir' to Cloudflare Pages ($ProjectName)..."
Invoke-Npx @('--yes', 'wrangler', 'pages', 'deploy', $portalDir, "--project-name=$ProjectName", '--branch=main')
if ($LASTEXITCODE -ne 0) {
    throw "Cloudflare Pages deploy failed with exit code $LASTEXITCODE."
}

$domainsUrl = 'https://dash.cloudflare.com/?to=/:account/workers-and-pages'
Write-Host ''
Write-Host '============================================================'
Write-Host "Deployed project : https://$ProjectName.pages.dev"
Write-Host "Cloudflare Pages : $domainsUrl (open '$ProjectName' -> Custom domains)"
Write-Host "Bind domain      : $Domain (and optional www.$Domain)"
Write-Host '============================================================'
if ($OpenDomainsPage) {
    Start-Process $domainsUrl
}
