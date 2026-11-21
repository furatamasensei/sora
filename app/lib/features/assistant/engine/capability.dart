import 'package:material_ui/material_ui.dart';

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
  const Capability(this.name, this.state, this.why);
  final String name;
  final CapState state;

  /// What Sora uses it for.
  final String why;
}

/// What Sora uses each capability for (the onboarding text, and the devices & permissions page).
const capabilityWhy = {
  'Mikrofon': 'Mendengar panggilan "Sora" dan perintahmu.',
  'Speaker': 'Membacakan jawaban Sora.',
  'Kamera': 'Melihat yang kamu tunjukkan saat kacamata tidak tersambung.',
  'Bluetooth': 'Tersambung ke kacamata.',
  'Lokasi': 'Mencari tempat terdekat dan memandu jalan.',
  'Notifikasi app': 'Menampilkan bahwa Sora sedang aktif di latar belakang.',
  'Baca notifikasi (pesan)': 'Membacakan pesan yang masuk saat kamu minta.',
  'Kontak': 'Menemukan orang yang kamu sebut untuk ditelepon atau dikirimi pesan.',
  'Telepon': 'Menelepon saat kamu minta.',
  'Kalender': 'Mengatur agenda Google Calendar-mu dari HP, laptop, atau kacamata.',
  'Tampil di atas app lain': 'Membuka Maps, musik, atau telepon saat HP di saku.',
};

/// A capability from whether the hardware is there and whether it may be used.
Capability capability(String name, {bool present = true, bool on = true, bool? granted}) => Capability(
  name,
  !present
      ? CapState.absent
      : granted == false
      ? CapState.needsPermission
      : !on
      ? CapState.off
      : CapState.ready,
  capabilityWhy[name] ?? '',
);
