import 'package:flutter_contacts/flutter_contacts.dart';
import 'package:flutter_phone_direct_caller/flutter_phone_direct_caller.dart';

import '../phone_tool.dart';

class CallTool extends PhoneTool {
  const CallTool();
  @override
  String get name => 'call';
  @override
  String get description => "Call someone from the phone's contacts."; // l10n-ignore: tool spec or result for the model
  @override
  Map<String, dynamic> get properties => {'contact': stringParam('Contact name.')};
  @override
  List<String> get required => const ['contact'];
  @override
  List<String> get permissions => const ['Telepon', 'Kontak'];

  @override
  Future<String> run(ToolArgs a) async {
    final contacts = await FlutterContacts.getAll(properties: {ContactProperty.name, ContactProperty.phone}, filter: ContactFilter.name(a.text('contact')));
    final c = contacts.where((c) => c.phones.isNotEmpty).firstOrNull;
    if (c == null) throw 'contact "${a.text('contact')}" not found or has no number'; // l10n-ignore: tool spec or result for the model
    final number = c.phones.first.normalizedNumber ?? c.phones.first.number;
    if (!(await FlutterPhoneDirectCaller.callNumber(number) ?? false)) throw 'could not place the call'; // l10n-ignore: tool spec or result for the model
    return 'Calling ${c.displayName ?? a.text('contact')} ($number).';
  }
}
