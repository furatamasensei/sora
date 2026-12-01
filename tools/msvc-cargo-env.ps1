# Pins the MSVC environment for every cargo run under ~/dev by writing ~/dev/.cargo/config.toml (machine-local).
# Build scripts (cc via ring, bindgen via whisper-rs-sys) rerun when VCINSTALLDIR, INCLUDE, LIB, … or LIBCLANG_PATH
# change, and everything above them rebuilds. vcvars64 sets them and a plain shell does not, so every switch between
# the two rebuilt ring, rustls, ureq, workspace-hack and the crates on top. Rerun after a Visual Studio or SDK update.
$vcvars = 'C:\Program Files (x86)\Microsoft Visual Studio\18\BuildTools\VC\Auxiliary\Build\vcvars64.bat'
$llvm = 'C:\Program Files\LLVM\bin' # whisper-rs-sys needs this libclang; the user-wide one is esp-clang (firmware)
$names = 'VCINSTALLDIR INCLUDE LIB LIBPATH EXTERNAL_INCLUDE WindowsSdkDir WindowsSDKVersion VCToolsVersion VSCMD_ARG_TGT_ARCH VSCMD_ARG_VCVARS_SPECTRE VSTEL_MSBuildProjectFullPath VCToolsInstallDir'
$dump = cmd /c "`"$vcvars`" >nul 2>&1 && set"
$lines = @(
  '# Written by sorarin/tools/msvc-cargo-env.ps1: the same MSVC environment for every cargo run, so build scripts'
  '# do not rerun (and rebuild everything above them) when switching between a plain shell and vcvars64.'
  '[env]'
)
foreach ($n in $names.Split(' ')) {
  $v = ($dump | Where-Object { $_ -like "$n=*" } | Select-Object -First 1)
  if (-not $v) { continue } # unset under vcvars too: stays unset everywhere
  $lines += "$n = { value = '$($v.Substring($n.Length + 1))', force = true }"
}
$lines += "LIBCLANG_PATH = { value = '$llvm', force = true }"
$dir = Join-Path $env:USERPROFILE 'dev\.cargo'
New-Item -ItemType Directory -Force $dir | Out-Null
[IO.File]::WriteAllLines((Join-Path $dir 'config.toml'), [string[]]$lines, (New-Object Text.UTF8Encoding $false))
"wrote $(Join-Path $dir 'config.toml') ($($lines.Count - 3) variables)"
