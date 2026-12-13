import 'package:flutter/widgets.dart';
import 'package:url_launcher/url_launcher.dart';

import '../phone_tool.dart';

class NavigationTool extends PhoneTool {
  const NavigationTool();
  @override
  String get name => 'navigate';
  @override
  String get description => 'Start Google Maps navigation on the phone to a destination.';
  @override
  Map<String, dynamic> get properties => {
    'destination': stringParam('Address or place name.'), // l10n-ignore: tool spec or result for the model
    'mode': {
      'type': 'string',
      'enum': ['walk', 'motorcycle', 'car'],
      'description': 'Default car.',
    },
  };
  @override
  List<String> get required => const ['destination'];
  // opens another app: overlay is needed only when Sora cannot stand in front of it (research.md R3)
  @override
  List<String> get permissions =>
      WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed ? const [] : const ['Tampil di atas app lain'];

  @override
  Future<String> run(ToolArgs a) async {
    final mode = {'walk': 'w', 'motorcycle': 'l', 'car': 'd'}[a.text('mode')] ?? 'd';
    final uri = Uri.parse('google.navigation:q=${Uri.encodeQueryComponent(a.text('destination'))}&mode=$mode');
    if (!await launchUrl(uri)) throw 'Google Maps is not available'; // l10n-ignore: tool spec or result for the model
    return 'Navigation to ${a.text('destination')} started in Google Maps.';
  }
}
