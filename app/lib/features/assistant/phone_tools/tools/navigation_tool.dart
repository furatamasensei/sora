import 'package:flutter/widgets.dart';
import 'package:url_launcher/url_launcher.dart';

import '../phone_tool.dart';

class NavigationTool extends PhoneTool {
  const NavigationTool();
  @override
  String get name => 'navigasi';
  @override
  String get description => 'Mulai navigasi Google Maps di HP ke suatu tujuan.';
  @override
  Map<String, dynamic> get properties => {
    'tujuan': stringParam('Alamat atau nama tempat.'), // l10n-ignore: tool spec or result for the model
    'moda': {
      'type': 'string',
      'enum': ['jalan', 'motor', 'mobil'],
      'description': 'Default mobil.',
    },
  };
  @override
  List<String> get required => const ['tujuan'];
  // opens another app: overlay is needed only when Sora cannot stand in front of it (research.md R3)
  @override
  List<String> get permissions =>
      WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed ? const [] : const ['Tampil di atas app lain'];

  @override
  Future<String> run(ToolArgs a) async {
    final mode = {'jalan': 'w', 'motor': 'l', 'mobil': 'd'}[a.text('moda')] ?? 'd';
    final uri = Uri.parse('google.navigation:q=${Uri.encodeQueryComponent(a.text('tujuan'))}&mode=$mode');
    if (!await launchUrl(uri)) throw 'Google Maps tidak tersedia'; // l10n-ignore: tool spec or result for the model
    return 'Navigasi ke ${a.text('tujuan')} dimulai di Google Maps.';
  }
}
