# Builds the two store-ready builds from one source folder:
#   dist/chromium  Chrome and Edge: background service worker, side_panel, no gecko, no sidebar_action
#   dist/firefox   Firefox: background scripts (no service worker), sidebar_action, gecko id, no side_panel
# Then zips both. Only the manifest differs between them; never edit dist/ by hand.
[CmdletBinding()]
param([string]$Root = (Join-Path $PSScriptRoot ".."))

$ErrorActionPreference = "Stop"
$root = (Resolve-Path $Root).Path
$dist = Join-Path $root "dist"
$source = Get-Content (Join-Path $root "manifest.json") -Raw

function Copy-Runtime([string]$to) {
  New-Item -ItemType Directory -Force -Path $to | Out-Null
  foreach ($name in @("manifest.json", "src", "panel", "_locales", "icons")) {
    $from = Join-Path $root $name
    if (Test-Path $from) { Copy-Item $from (Join-Path $to $name) -Recurse -Force }
  }
}

function Write-Manifest($obj, [string]$to) {
  $json = $obj | ConvertTo-Json -Depth 20
  $path = Join-Path $to "manifest.json"
  # UTF-8 without BOM: browsers reject a manifest that starts with one
  [System.IO.File]::WriteAllText($path, $json, (New-Object System.Text.UTF8Encoding($false)))
}

function Remove-Permission($manifest, [string]$name) {
  $manifest.permissions = @($manifest.permissions | Where-Object { $_ -ne $name })
}

if (Test-Path $dist) { Remove-Item $dist -Recurse -Force }
New-Item -ItemType Directory -Force -Path $dist | Out-Null

$chromium = $source | ConvertFrom-Json
$chromium.background.PSObject.Properties.Remove("scripts")
$chromium.PSObject.Properties.Remove("browser_specific_settings")
$chromium.PSObject.Properties.Remove("sidebar_action")
Remove-Permission $chromium "sidebarAction"

$firefox = $source | ConvertFrom-Json
$firefox.background.PSObject.Properties.Remove("service_worker")
$firefox.PSObject.Properties.Remove("side_panel")
$firefox.PSObject.Properties.Remove("key")
Remove-Permission $firefox "sidePanel"

$chromiumDir = Join-Path $dist "chromium"
$firefoxDir = Join-Path $dist "firefox"
Copy-Runtime $chromiumDir
Copy-Runtime $firefoxDir
Write-Manifest $chromium $chromiumDir
Write-Manifest $firefox $firefoxDir

foreach ($browser in @("chromium", "firefox")) {
  $zip = Join-Path $dist "sorarin-$browser.zip"
  Compress-Archive -Path (Join-Path $dist $browser "*") -DestinationPath $zip -Force
  Write-Host "built $browser -> $zip"
}
