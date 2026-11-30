# Satu UI — Tahap 2 (satu kode Bluetooth) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans. Steps use checkbox (`- [ ]`) syntax.

**Goal:** `Bridge` memakai `universal_ble` sehingga HP dan desktop (Linux, Windows, macOS) tersambung ke kacamata dengan kode Bluetooth yang sama; desktop tanpa Bluetooth memakai USB.

**Architecture:** `Bridge` (bridge.dart) tetap satu kelas dengan protokol JSON-baris yang sama; hanya lapisan BLE diganti. `DesktopEngine` membuat `Bridge` (tanpa tool, tanpa cek suara) dan memilih `pairFeed`: Bridge bila adapter `poweredOn`, feed USB bila tidak.

**Tech Stack:** `universal_ble` 3.1 (BlueZ di Linux), Flutter.

**Spec:** `docs/superpowers/specs/2026-11-19-one-ui-design.md` ("Link ke kacamata").

## Global Constraints

- Linux tetap didukung; Android tetap jalan persis seperti sebelumnya (scan beacon, MTU 512, hello+tools, tool call, voice check, lokasi, scan/pair).
- Satu kode Bluetooth: tidak ada `if (Platform...)` di bridge.dart.
- Tidak ada fitur hilang. `flutter_reactive_ble` dihapus dari pubspec setelah tidak dipakai.

## Review Focus

- Bluetooth komputer mati / tidak ada adapter → feed USB dipakai, halaman pairing tetap menampilkan preview lewat USB.
- Bluetooth dinyalakan saat app jalan → beralih ke Bridge tanpa restart.
- Notifikasi BLE yang memotong satu baris JSON di tengah → baris tetap tersusun (buffer per baris, seperti sekarang).
- Kacamata sudah tersambung ke HP → desktop tidak menemukan/terhubung; preview tetap lewat USB bila kabel ada.
- Info kacamata "HP terhubung" saat yang tersambung lewat Bluetooth adalah komputer itu sendiri → ikon HP di desktop tidak menyala karena dirinya.

---

### Task 1: `isSora` dan Bridge di atas universal_ble

**Files:** Modify `app/lib/bridge.dart`, `app/pubspec.yaml`; Test `app/test/bridge_test.dart`

**Interfaces:** Produces `bool isSora(BleDevice d)`; `Bridge` publik tetap (konstruktor, `start()`, `send`, `sendLocation`, `status`, `connected`, `scan`, `pairStatus`) + `Future<void> stop()`.

- [ ] **Step 1: Failing test** `bridge_test.dart`: `isSora(BleDevice(deviceId: 'a', name: 'Sora'))` true; `isSora(BleDevice(deviceId: 'b', name: null, manufacturerDataList: [ManufacturerData(0xFFFF, Uint8List.fromList([0x59, 1]))]))` true; `isSora(BleDevice(deviceId: 'c', name: 'Mouse'))` false.
- [ ] **Step 2:** `flutter test test/bridge_test.dart` → FAIL (isSora takes DiscoveredDevice).
- [ ] **Step 3:** Ganti lapisan BLE: `UniversalBle.availabilityStream`/`getBluetoothAvailabilityState` (pesan status per `AvailabilityState`: `poweredOff` → 'Bluetooth mati', `unauthorized` → 'izin Bluetooth belum diberikan', `unsupported` → 'perangkat ini tidak mendukung Bluetooth LE'), `startScan` + `scanStream.firstWhere(isSora)` 12 s lalu `stopScan`, `connect(id, timeout: 20 s)`, `connectionStream(id)` untuk putus, `requestMtu(id, 512)`, `discoverServices`, `subscribeNotifications` + `characteristicValueStream`, `write(..., withoutResponse: false)`. Hapus `flutter_reactive_ble`.
- [ ] **Step 4:** `flutter test` → PASS; `dart analyze lib` tanpa error.
- [ ] **Step 5:** Commit `App: Bridge on universal_ble (one Bluetooth code for phone and computer)`.

### Task 2: Desktop memakai Bridge bila ada Bluetooth

**Files:** Modify `app/lib/engine_desktop.dart`, `app/lib/engine.dart` (bila perlu)

**Interfaces:** Consumes Task 1 `Bridge`. `DesktopEngine.pairFeed` → `Bridge` saat `AvailabilityState.poweredOn`, selain itu feed USB; diperbarui lewat `UniversalBle.availabilityStream` dan `notifyListeners()`.

- [ ] **Step 1:** `DesktopEngine.start` membuat `Bridge(deviceName: 'Komputer', tools: const [], run: (_, _) async => throw 'komputer tidak meminjamkan tool lewat Bluetooth', log: ...)` dan menjalankannya bila Bluetooth ada. Ikon HP: `phoneLinked` hanya bila nama pendamping yang dilaporkan kacamata bukan 'Komputer' (hub: `UiView.phoneLinked` dihitung dari `DeviceInfo.phone`; tambah `phone_name` ke UiView atau bandingkan di hub).
- [ ] **Step 2:** `devices` Kacamata: on bila USB `ok` **atau** Bridge `connected`; detail = status Bridge bila tidak ada USB.
- [ ] **Step 3: Verify** di Linux: `flutter run -d linux --dart-define-from-file=.env`; log menunjukkan Bridge 'mencari kacamata…' → 'tersambung ke kacamata' (kacamata belum dipasangkan, HP tidak terhubung), halaman pairing menampilkan preview. Dengan `rfkill block bluetooth` → feed USB.
- [ ] **Step 4:** Commit `App: desktop links to the glasses over Bluetooth like the phone, USB when there is none`.
