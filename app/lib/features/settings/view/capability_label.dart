import '../../../l10n/l10n.dart';

/// The engine names capabilities in Indonesian; the screens show the same capability in the app's language.
String capabilityLabel(AppLocalizations l10n, String name) => switch (name) {
  'Mikrofon' => l10n.permissionMic,
  'Bluetooth' => l10n.permissionBluetooth,
  'Lokasi' => l10n.permissionLocation,
  'Notifikasi app' => l10n.permissionNotifications,
  'Baca notifikasi (pesan)' => l10n.permissionReadNotifications,
  'Kontak' => l10n.permissionContacts,
  'Telepon' => l10n.permissionPhone,
  'Kalender' => l10n.permissionCalendar,
  'Tampil di atas app lain' => l10n.permissionOverlay,
  _ => name,
};
