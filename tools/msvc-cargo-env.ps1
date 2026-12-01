# Pins the build environment for every Rust project on this machine, in ~/.cargo/config.toml (machine-local).
# Build scripts (cc in ring/zstd/…, bindgen) rerun when VCINSTALLDIR, INCLUDE, LIB, … or LIBCLANG_PATH change, and
# everything above them rebuilds. vcvars64 sets the MSVC ones and a plain shell does not, so every switch between the
# two rebuilt half the dependency tree. Rerun after a Visual Studio or Windows SDK update.
# LIBCLANG_PATH: LLVM unless the shell sets its own (force = false), so ESP work keeps esp-clang by running
# ~/export-esp.ps1 first, and every other shell gets LLVM the same way each time.
$vcvars = 'C:\Program Files (x86)\Microsoft Visual Studio\18\BuildTools\VC\Auxiliary\Build\vcvars64.bat'
$llvm = 'C:\Program Files\LLVM\bin'
$names = 'VCINSTALLDIR INCLUDE LIB LIBPATH EXTERNAL_INCLUDE WindowsSdkDir WindowsSDKVersion VCToolsVersion VSCMD_ARG_TGT_ARCH VSCMD_ARG_VCVARS_SPECTRE VSTEL_MSBuildProjectFullPath VCToolsInstallDir'
$begin = '# >>> msvc-cargo-env (written by sorarin/tools/msvc-cargo-env.ps1; edit there)'
$end = '# <<< msvc-cargo-env'
$dump = cmd /c "`"$vcvars`" >nul 2>&1 && set"
$block = @($begin, '[env]')
foreach ($n in $names.Split(' ')) {
  $v = ($dump | Where-Object { $_ -like "$n=*" } | Select-Object -First 1)
  if (-not $v) { continue } # unset under vcvars too: stays unset everywhere
  $block += "$n = { value = '$($v.Substring($n.Length + 1))', force = true }"
}
$block += "LIBCLANG_PATH = { value = '$llvm', force = false }"
$block += $end
$file = Join-Path $env:USERPROFILE '.cargo\config.toml'
$old = if (Test-Path $file) { [IO.File]::ReadAllLines($file) } else { @() }
# keep everything else in the file; replace only our block
$keep = @(); $inside = $false
foreach ($l in $old) {
  if ($l -eq $begin) { $inside = $true; continue }
  if ($l -eq $end) { $inside = $false; continue }
  if (-not $inside) { $keep += $l }
}
[IO.File]::WriteAllLines($file, [string[]]($keep + $block), (New-Object Text.UTF8Encoding $false))
"wrote $file ($($block.Count - 4) variables)"
