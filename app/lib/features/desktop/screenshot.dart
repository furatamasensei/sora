// A screenshot of this computer's screen as JPEG: what the model reads when asked about something on the display.
// Windows captures through a hidden PowerShell (the host's CopyFromScreen port); Linux and macOS through sora/screen.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';

const _channel = MethodChannel('sora/screen');

/// Full screen as JPEG, at most ~1.1 MB of bytes so its base64 stays under the server's 1.5 MB limit.
Future<Uint8List> captureScreen() async {
  if (Platform.isWindows) return _windows();
  if (Platform.isMacOS || Platform.isLinux) {
    try {
      final jpeg = await _channel.invokeMethod<Uint8List>('capture');
      if (jpeg == null || jpeg.isEmpty) throw 'layar ini tidak bisa dilihat'; // l10n-ignore: tool result read by the model
      return jpeg;
    } on MissingPluginException {
      throw 'tangkapan layar belum didukung di sistem ini'; // l10n-ignore: tool result read by the model
    } on PlatformException catch (e) {
      throw e.message ?? 'tangkapan layar gagal'; // l10n-ignore: tool result read by the model
    }
  }
  throw 'tangkapan layar belum didukung di sistem ini'; // l10n-ignore: tool result read by the model
}

/// The primary screen through .NET's Graphics.CopyFromScreen in a hidden PowerShell (DPI aware, so a scaled display
/// is captured whole), saved as a JPEG: full size first, then 3/4 each round until it fits the size limit.
Future<Uint8List> _windows() async {
  final path = '${Directory.systemTemp.path}/sora-screen-$pid.jpg';
  final script = '''
\$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Windows.Forms,System.Drawing
Add-Type -Name D -Namespace W -MemberDefinition '[DllImport("user32.dll")] public static extern bool SetProcessDPIAware();'
[W.D]::SetProcessDPIAware() | Out-Null
\$b = [System.Windows.Forms.Screen]::PrimaryScreen.Bounds
\$img = New-Object System.Drawing.Bitmap \$b.Width, \$b.Height
\$g = [System.Drawing.Graphics]::FromImage(\$img)
\$g.CopyFromScreen(\$b.Location, [System.Drawing.Point]::Empty, \$b.Size)
\$g.Dispose()
\$codec = [System.Drawing.Imaging.ImageCodecInfo]::GetImageEncoders() | Where-Object { \$_.MimeType -eq 'image/jpeg' }
\$ps = New-Object System.Drawing.Imaging.EncoderParameters 1
\$ps.Param[0] = New-Object System.Drawing.Imaging.EncoderParameter ([System.Drawing.Imaging.Encoder]::Quality), 85L
\$path = '${path.replaceAll("'", "''")}'
while (\$true) {
  \$img.Save(\$path, \$codec, \$ps)
  if ((Get-Item \$path).Length -le 1100000 -or \$img.Width -le 640) { break }
  \$small = New-Object System.Drawing.Bitmap ([int](\$img.Width * 0.75)), ([int](\$img.Height * 0.75))
  \$sg = [System.Drawing.Graphics]::FromImage(\$small)
  \$sg.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
  \$sg.DrawImage(\$img, 0, 0, \$small.Width, \$small.Height)
  \$sg.Dispose()
  \$img.Dispose()
  \$img = \$small
}
\$img.Dispose()
''';
  final Process process;
  try {
    // fed on stdin: no command-line quoting of the C# string or the path; a GUI parent shows no console
    process = await Process.start('powershell', [
      '-NoProfile',
      '-NonInteractive',
      '-WindowStyle',
      'Hidden',
      '-Command',
      '-',
    ]);
  } catch (e) {
    throw 'tangkapan layar gagal dijalankan: $e'; // l10n-ignore: tool result read by the model
  }
  process.stdout.drain<void>();
  process.stderr.drain<void>();
  try {
    process.stdin.add(utf8.encode(script));
    await process.stdin.close();
  } catch (_) {
    // the script failed before reading it; the exit code says so
  }
  final code = await process.exitCode;
  final file = File(path);
  final Uint8List? jpeg;
  try {
    jpeg = await file.readAsBytes();
  } catch (e) {
    throw 'berkas tangkapan layar tidak terbaca: $e'; // l10n-ignore: tool result read by the model
  } finally {
    try {
      await file.delete();
    } catch (_) {
      // never written
    }
  }
  if (code != 0 || jpeg.length < 2) throw 'tangkapan layar gagal'; // l10n-ignore: tool result read by the model
  return jpeg;
}
