import 'package:flutter_contacts/flutter_contacts.dart';
import 'package:flutter_phone_direct_caller/flutter_phone_direct_caller.dart';

import '../phone_tool.dart';

class CallTool extends PhoneTool {
  const CallTool();
  @override
  String get name => 'telepon';
  @override
  String get description => 'Telepon seseorang dari kontak HP.'; // l10n-ignore: tool spec or result for the model
  @override
  Map<String, dynamic> get properties => {'kontak': stringParam('Nama kontak.')};
  @override
  List<String> get required => const ['kontak'];
  @override
  List<String> get permissions => const ['Telepon', 'Kontak'];

  @override
  Future<String> run(ToolArgs a) async {
    final contacts = await FlutterContacts.getAll(properties: {ContactProperty.name, ContactProperty.phone}, filter: ContactFilter.name(a.text('kontak')));
    final c = contacts.where((c) => c.phones.isNotEmpty).firstOrNull;
    if (c == null) throw 'kontak "${a.text('kontak')}" tidak ditemukan atau tidak punya nomor'; // l10n-ignore: tool spec or result for the model
    final number = c.phones.first.normalizedNumber ?? c.phones.first.number;
    if (!(await FlutterPhoneDirectCaller.callNumber(number) ?? false)) throw 'gagal menelepon'; // l10n-ignore: tool spec or result for the model
    return 'Menelepon ${c.displayName ?? a.text('kontak')} ($number).';
  }
}
