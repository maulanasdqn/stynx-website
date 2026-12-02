# Stynx installer for Windows.
#
#   irm https://stynx.app/install.ps1 | iex
#
# Installs the Stynx desktop app from the latest GitHub release, and the
# `stynx` CLI with cargo when cargo is available. Run it again to update.
#
# Environment:
#   $env:STYNX_SKIP_CLI = "1"   do not install the CLI
#   $env:STYNX_SKIP_APP = "1"   do not install the desktop app

$ErrorActionPreference = "Stop"
$ProgressPreference = "SilentlyContinue"
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

$Repo = "maulanasdqn/stynx-code"
$Api = "https://api.github.com/repos/$Repo/releases?per_page=30"

function Step($Message) { Write-Host "==> $Message" -ForegroundColor White }
function Done($Message) { Write-Host "OK  $Message" -ForegroundColor Green }
function Fail($Message) { Write-Host "error: $Message" -ForegroundColor Red; throw $Message }

function Install-App {
  if ($env:PROCESSOR_ARCHITECTURE -ne "AMD64") {
    Fail "the desktop app is only built for x86_64 Windows"
  }
  $releases = Invoke-RestMethod -Uri $Api -Headers @{ "User-Agent" = "stynx-installer" }
  $asset = $null
  $version = $null
  foreach ($release in $releases) {
    if ($release.draft -or -not $release.tag_name.StartsWith("desktop-v")) { continue }
    $asset = $release.assets | Where-Object { $_.name -match "_x64-setup\.exe$" } | Select-Object -First 1
    if ($asset) { $version = $release.tag_name.Substring(9); break }
  }
  if (-not $asset) { Fail "no Windows build found on GitHub Releases" }

  $installer = Join-Path $env:TEMP $asset.name
  Step "Downloading $($asset.name)"
  Invoke-WebRequest -Uri $asset.browser_download_url -OutFile $installer -UseBasicParsing

  Step "Installing Stynx $version"
  $process = Start-Process -FilePath $installer -ArgumentList "/S" -Wait -PassThru
  Remove-Item $installer -Force -ErrorAction SilentlyContinue
  if ($process.ExitCode -ne 0) { Fail "the installer exited with code $($process.ExitCode)" }
  Done "Stynx $version installed. Open it from the Start menu"
}

function Install-Cli {
  if (Get-Command stynx -ErrorAction SilentlyContinue) {
    Done "The stynx CLI is already installed"
    return
  }
  if (-not (Get-Command cargo -ErrorAction SilentlyContinue)) {
    Write-Host "Skipped the stynx CLI: cargo was not found. Install Rust from https://rustup.rs, then run: cargo install stynx-code" -ForegroundColor DarkGray
    return
  }
  Step "Installing the stynx CLI with cargo (this compiles from source and can take a few minutes)"
  cargo install --locked stynx-code
  if ($LASTEXITCODE -ne 0) { cargo install stynx-code }
  if ($LASTEXITCODE -ne 0) { Fail "cargo install stynx-code failed" }
  Done "The stynx CLI is installed. Run: stynx"
}

Write-Host "Stynx installer" -ForegroundColor White
if ($env:STYNX_SKIP_APP -ne "1") { Install-App }
if ($env:STYNX_SKIP_CLI -ne "1") { Install-Cli }
Write-Host ""
Done "All done. Run this command again at any time to update."
