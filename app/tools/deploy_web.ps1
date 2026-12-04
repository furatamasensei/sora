# Sora's web build to Cloudflare Pages. Run from `app/` on a machine with the cf CLI (`wrangler`) logged in.
# The server it talks to is `sorarinServer` in lib/core/config.dart unless SORARIN_SERVER is set here.
$ErrorActionPreference = 'Stop'
Set-Location (Split-Path $PSScriptRoot -Parent)

$args = @('build', 'web', '--release', '-t', 'lib/main_web.dart', '-o', 'build/web')
if ($env:SORARIN_SERVER) { $args += @('--dart-define=SORARIN_SERVER=' + $env:SORARIN_SERVER) }
flutter @args

if (-not (Test-Path 'build/web/index.html')) { throw 'build/web missing: the web build did not run' }
wrangler pages deploy build/web --project-name sora-web --branch main