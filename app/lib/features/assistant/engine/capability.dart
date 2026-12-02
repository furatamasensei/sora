import 'package:material_ui/material_ui.dart';

import 'engine_texts.dart';

/// Where one capability (a piece of hardware, or what the OS lets Sora use) stands on this device.
enum CapState {
  /// The hardware isn't there (a desktop without a webcam): nothing to ask for.
  absent,

  /// There but switched off (Bluetooth off).
  off,
  needsPermission,
  denied,
  ready,
}

@immutable
class Capability {
  const Capability(this.id, this.name, this.state, this.why);

  /// The stable key in every language: permissions, setup steps and grants use it.
  final String id;

  /// What a page shows.
  final String name;
  final CapState state;

  /// What Sora uses it for.
  final String why;
}

/// Every capability this app can ask for, by id, in the order they are explained.
const capabilityIds = [
  'Mikrofon',
  'Speaker',
  'Kamera',
  'Bluetooth',
  'Lokasi',
  'Notifikasi app',
  'Baca notifikasi (pesan)',
  'Kontak',
  'Telepon',
  'Kalender',
  'Tampil di atas app lain',
];

String capabilityLabel(String id) => switch (id) {
  'Mikrofon' => engineTexts.engineCapMicrophone,
  'Speaker' => engineTexts.engineCapSpeaker,
  'Kamera' => engineTexts.engineCapCamera,
  'Bluetooth' => engineTexts.engineCapBluetooth,
  'Lokasi' => engineTexts.engineCapLocation,
  'Notifikasi app' => engineTexts.engineCapNotifications,
  'Baca notifikasi (pesan)' => engineTexts.engineCapReadNotifications,
  'Kontak' => engineTexts.engineCapContacts,
  'Telepon' => engineTexts.engineCapPhone,
  'Kalender' => engineTexts.engineCapCalendar,
  'Tampil di atas app lain' => engineTexts.engineCapOverlay,
  _ => id,
};

String capabilityHint(String id) => switch (id) {
  'Mikrofon' => engineTexts.engineHintMicrophone,
  'Speaker' => engineTexts.engineHintSpeaker,
  'Kamera' => engineTexts.engineHintCamera,
  'Bluetooth' => engineTexts.engineHintBluetooth,
  'Lokasi' => engineTexts.engineHintLocation,
  'Notifikasi app' => engineTexts.engineHintNotifications,
  'Baca notifikasi (pesan)' => engineTexts.engineHintReadNotifications,
  'Kontak' => engineTexts.engineHintContacts,
  'Telepon' => engineTexts.engineHintPhone,
  'Kalender' => engineTexts.engineHintCalendar,
  'Tampil di atas app lain' => engineTexts.engineHintOverlay,
  _ => '',
};

/// The id behind a label a page read from [Capability.name]: grants take either.
String capabilityKey(String name) => capabilityIds.contains(name)
    ? name
    : capabilityIds.firstWhere((id) => capabilityLabel(id) == name, orElse: () => name);

/// What Sora uses each capability for, by id (the onboarding asks by its step's id).
Map<String, String> get capabilityWhy => {for (final id in capabilityIds) id: capabilityHint(id)};

/// A capability from whether the hardware is there and whether it may be used.
Capability capability(String id, {bool present = true, bool on = true, bool? granted}) => Capability(
  id,
  capabilityLabel(id),
  !present
      ? CapState.absent
      : granted == false
      ? CapState.needsPermission
      : !on
      ? CapState.off
      : CapState.ready,
  capabilityHint(id),
);
