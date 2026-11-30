import 'dart:io' show Platform;

import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tabler_icons_plus/tabler_icons_plus.dart';

import '../../../chat/view/session_list.dart';

/// The menu: every page off the home screen.
class HomeDrawer extends StatelessWidget {
  const HomeDrawer({super.key});

  static const _items = [
    (TablerIcons.shieldCheck, 'Perangkat & izin', '/permissions'),
    (TablerIcons.checklist, 'To-do', '/todo'),
    (TablerIcons.notes, 'Catatan', '/notes'),
    (TablerIcons.wallet, 'Keuangan', '/finance'),
    (TablerIcons.eyeglass, 'Kacamata', '/glasses'),
    (TablerIcons.deviceDesktop, 'Tautkan komputer', '/link-computer'),
    (TablerIcons.settings, 'Pengaturan', '/settings'),
  ];

  @override
  Widget build(BuildContext context) => Drawer(
    child: SafeArea(
      child: ListView(
        children: [
          const SessionList(),
          for (final (icon, title, path) in _items)
            // only a phone scans a computer's QR
            if (path != '/link-computer' || Platform.isAndroid)
              ListTile(
                leading: Icon(icon),
                title: Text(title),
                onTap: () {
                  Navigator.pop(context); // the drawer
                  context.push(path);
                },
              ),
        ],
      ),
    ),
  );
}
