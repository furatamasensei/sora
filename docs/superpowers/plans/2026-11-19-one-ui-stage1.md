# Satu UI — Tahap 1 (satu UI + Engine) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** HP dan desktop memakai satu kode UI (login → onboarding → home → drawer Kacamata/Pengaturan/Profil), yang berbeda hanya mesin di belakangnya.

**Architecture:** `Engine` (abstrak, `ChangeNotifier`) menerjemahkan sinyal Rust platform (`PhoneView`/`PhoneCommand` di Android, `UiView`/`UiCommand` di desktop) ke model `SoraView` bersama. Semua halaman memakai `Engine`. Chrome jendela desktop (title bar, island, frame) dipasang sekali di `MaterialApp.builder`.

**Tech Stack:** Flutter 3 + rinf (Dart↔Rust signals), Rust hub di `app/native/hub`, `host/` crate.

**Spec:** `docs/superpowers/specs/2026-11-19-one-ui-design.md` (tahap 1 dari 3; Bluetooth satu kode = tahap 2, kemampuan perangkat + cpal/nokhwa = tahap 3).

## Global Constraints

- Satu codebase UI: tidak ada halaman/widget/alur yang ada dua salinan. `Platform.isAndroid` hanya di `main.dart` (memilih engine) dan di dalam engine.
- Tidak ada fitur yang hilang di Android maupun Linux. Semua bagian Pengaturan desktop sekarang (port, sambung/putus, reset board, kamera 10 dtk, .env, biaya, mode mandiri, WiFi kacamata, Bluetooth kacamata, log) dan HP (izin, status link, log) tetap ada.
- Ambang responsif 720 dp; konten halaman lebar dibatasi `maxWidth: 640`.
- Teks UI berbahasa Indonesia, sama dengan teks yang ada sekarang (salin, jangan tulis ulang).
- Desktop dijalankan dengan `flutter run -d linux --dart-define-from-file=.env`; Android dengan `flutter run -d <hp>`. Jangan `flutter install`.

## Review Focus

- Desktop tanpa sesi tersimpan saat pertama buka → halaman login muncul, tombol membuka browser; menutup browser tanpa login → pesan galat, tetap di halaman login (bukan crash, bukan hang lebih dari 5 menit tanpa pesan).
- Hot restart di desktop saat hub masih memegang `/dev/ttyACM0` → tetap tersambung (perilaku `desktop.rs start()` yang ada tidak boleh rusak).
- Jendela desktop disempitkan < 720 dp → tata letak HP, tanpa overflow (kuning-hitam) di home, pairing, pengaturan.
- Island desktop (jendela tidak fokus saat Sora bekerja) tetap muncul dan kembali — dipindah ke chrome, perilakunya sama.
- HP: urutan onboarding dan izin sama persis dengan sekarang (welcome → info → izin yang kurang → voice → glasses → done).

---

## File Structure

- Create `app/lib/engine.dart` — `SoraView`, `DeviceStatus`, `Engine` (abstrak), `SettingsSection`.
- Create `app/lib/engine_phone.dart` — `PhoneEngine` (isi non-UI `_PhoneHomeState`: izin, foreground service, Bridge, GPS, tool HP, voice check).
- Create `app/lib/engine_desktop.dart` — `DesktopEngine` (UiView/PhotoBlob/ScanBlob, UiCommand, USB `PairFeed`, bagian Pengaturan desktop).
- Create `app/lib/home.dart` — `SoraHome` (boot, home, halaman rekam suara wajib), `LoginPage`, `ProfilePage`, `Avatar`.
- Create `app/lib/onboarding.dart` — `Onboarding` (pindahan `_Onboarding`).
- Create `app/lib/settings.dart` — `SettingsPage` (bagian bersama + `engine.extraSettings`), `PermissionsPage` (pindahan `_Permissions`).
- Modify `app/lib/desktop.dart` — sisa: `DesktopChrome` (frame, title bar, island). Hapus `DesktopHome`, `_Settings`, `_UsbFeed`.
- Delete `app/lib/phone.dart`.
- Modify `app/lib/main.dart` — pilih engine, `home: SoraHome(engine)`, builder memakai `DesktopChrome`.
- Modify `app/lib/glasses.dart` — hapus `keepOpen`; responsif.
- Modify `app/native/hub/src/desktop.rs`, `app/native/hub/src/signals/mod.rs`, `host/src/assistant.rs` — `PhonePlay` juga di desktop.
- Tests: `app/test/engine_test.dart`, `app/test/glasses_test.dart`.

---

### Task 1: `SoraView` dan `Engine`

**Files:**
- Create: `app/lib/engine.dart`
- Test: `app/test/engine_test.dart`

**Interfaces:**
- Produces:
  - `class SoraView` (immutable, semua field final): `String listen` (`idle|checking|awake|busy`), `String heard`, `int heardId`, `double speakLevel`, `double micLevel`, `bool userVoice` (suara pengguna terdengar sekarang), `bool ear` (mic perangkat ini terbuka), `int enrollStep`, `int enrollTotal`, `String enrollLine`, `List<String> aiMissing`, `String aiHint` (kalimat lengkap untuk home bila `aiMissing` tidak kosong), `String activity`, `String reply`, `double voice`, `String wake`, `String providers`, `bool hasTts`, `bool speak`, `List<String> log`, `String notice`, `bool signedOut`.
  - `SoraView.fromPhone(PhoneView v)` dan `SoraView.fromDesktop(UiView v)`.
  - `class DeviceStatus { final IconData icon; final String label; final bool on; final String? detail; }`
  - `abstract class Engine extends ChangeNotifier`:
    - `SoraView? get view`
    - `List<DeviceStatus> get devices` (urutan HP, Komputer, Kacamata)
    - `PairFeed? get pairFeed`
    - `List<String> get setupSteps` (nama izin yang belum diberikan, urutan tampil)
    - `Map<String, bool> get permissions`
    - `Future<void> refreshPermissions()`, `Future<void> grant(String name)`
    - `Future<void> start(String session)`; `void session(String token)`
    - `bool get started`
    - `void startEnroll()`, `void forgetVoice()`, `void setThreshold(double v)`, `void setSpeak(bool on)`, `void play(Uint8List pcm)`, `void clearNotice()`
    - `List<SettingsSection> get extraSettings` dengan `class SettingsSection { final String title; final WidgetBuilder build; }`
    - `bool get hasPermissionsPage` (HP true)
    - `String get linkText` (teks status link untuk bagian "Kacamata" di Pengaturan)

- [ ] **Step 1: Write the failing tests** (`engine_test.dart`)

```dart
test('phone view maps', () {
  final v = SoraView.fromPhone(PhoneView(aiMissing: ['GROQ_API_KEY'], listen: 'awake', wake: 'sora', providers: 'p', hasTts: true, speak: true, voice: 0.4, enrollStep: 0, enrollTotal: 3, enrollLine: '', ear: true, micSpeaking: true, micLevel: 0.3, heard: 'hai', heardId: 2, speakLevel: 0, activity: '', reply: 'r', log: ['a'], lanPeers: ['laptop'], signedOut: false));
  expect(v.userVoice, true);
  expect(v.aiHint, 'Asisten mati: GROQ_API_KEY');
  expect(v.notice, '');
});
test('desktop view maps', () {
  // build UiView with every field; micVoice 0.6, micSpeaking false, envPath '/x/.env', aiMissing ['A'], notice 'n'
  expect(v.userVoice, true);            // micVoice > 0.5
  expect(v.aiHint, 'Asisten mati: isi A di /x/.env');
  expect(v.ear, true);
  expect(v.signedOut, false);
});
```

- [ ] **Step 2: Run** `cd app && flutter test test/engine_test.dart` → FAIL (SoraView undefined).
- [ ] **Step 3: Implement** `engine.dart`. `aiHint` teksnya disalin dari home HP (`'Asisten mati: ${aiMissing.join(', ')}'`) dan desktop (`'Asisten mati: isi ${...} di ${envPath}'`).
- [ ] **Step 4: Run** → PASS.
- [ ] **Step 5: Commit** `App: shared SoraView and Engine interface`.

### Task 2: `DesktopEngine` + klip onboarding di desktop

**Files:**
- Create: `app/lib/engine_desktop.dart`
- Modify: `app/native/hub/src/signals/mod.rs` (hapus `cfg_attr(not(android), allow(dead_code))` dari `PhonePlay`), `app/native/hub/src/desktop.rs`, `host/src/assistant.rs`, `host/src/hub.rs`

**Interfaces:**
- Consumes: Task 1 `Engine`, `SoraView.fromDesktop`, `PairFeed` (glasses.dart).
- Produces: `class DesktopEngine extends Engine` (konstruktor tanpa argumen; berlangganan `UiView`, `PhotoBlob`, `ScanBlob` di konstruktor); `Map<int, Uint8List> photos`; `UiView? raw` (untuk bagian Pengaturan desktop). Rust: `pub fn play_clip(pcm: Vec<u8>)` di `host/src/assistant.rs` (memutar lewat `Aplay`, klip baru menghentikan yang lama, kosong = berhenti); `Hub::play_clip(&mut self, pcm: Vec<u8>)` meneruskannya.

- [ ] **Step 1:** `extraSettings` = bagian "Kacamata" (port/sambung/reset/kamera, info, presence), "Asisten" khusus desktop (biaya, mode mandiri, "Muat ulang .env"), "WiFi kacamata", "Bluetooth kacamata" — **pindahkan** widgetnya dari `_SettingsState.build` di `desktop.dart` apa adanya (termasuk dialog password WiFi). `devices`: HP = `raw.phoneLinked`, Komputer = selalu on, Kacamata = `linkState == 'ok'` + `presenceRssi` dBm (salin dari `_fullPage`). `setupSteps`/`permissions` kosong, `grant` no-op, `hasPermissionsPage` false, `start` = set `started`, `session` no-op. Feed USB: pindahkan `_UsbFeed` dan logika `pairSeq` dari `desktop.dart`.
- [ ] **Step 2:** Rust: `desktop.rs` berlangganan `PhonePlay::get_dart_signal_receiver()` → `Msg::Play(Vec<u8>)` → `hub.play_clip(pcm)`.
- [ ] **Step 3: Verify** `cd app/native/hub && cargo check` bersih dan `cd app && dart analyze lib` tanpa error.
- [ ] **Step 4: Commit** `App: DesktopEngine; desktop plays onboarding clips`.

### Task 3: `PhoneEngine`

**Files:**
- Create: `app/lib/engine_phone.dart`

**Interfaces:**
- Consumes: Task 1.
- Produces: `class PhoneEngine extends Engine`. `start(session)` = isi `_PhoneHomeState.start()` (foreground service, Bridge, `PhoneCommandStart(env: sessionEnv(session), …)`, GPS). `grant`/`refreshPermissions` = isi yang ada (map izin dengan urutan dan nama yang sama). Tool HP (`PhoneToolCall` → `runPhoneTool`) dan `_verify` di konstruktor. `AppLifecycleListener` → `PhoneCommandFront`. `devices`: HP on, Komputer = `lanPeers.contains('laptop')`, Kacamata = link Bridge + status. `linkText` = status Bridge. `hasPermissionsPage` true. `play` = `PhonePlay().sendSignalToRust(pcm)`. `extraSettings` = kosong (bagian "Kacamata" HP memakai `linkText` + teks penjelasan yang ada, ditampilkan oleh SettingsPage bersama).

- [ ] **Step 1:** Pindahkan kode (tanpa mengubah perilaku) dari `phone.dart`.
- [ ] **Step 2: Verify** `dart analyze lib` tanpa error.
- [ ] **Step 3: Commit** `App: PhoneEngine`.

### Task 4: UI bersama, hapus `phone.dart` dan `DesktopHome`

**Files:**
- Create: `app/lib/home.dart`, `app/lib/onboarding.dart`, `app/lib/settings.dart`
- Modify: `app/lib/desktop.dart`, `app/lib/main.dart`
- Delete: `app/lib/phone.dart`

**Interfaces:**
- Consumes: Task 1–3.
- Produces: `class SoraHome extends StatefulWidget { const SoraHome({required Engine engine}); }`; `class DesktopChrome extends StatelessWidget { const DesktopChrome({required Engine engine, required Widget child}); }`.

- [ ] **Step 1:** `home.dart`: `_boot` HP apa adanya (login → `profile()` → `refreshPermissions` → onboarding pertama kali (`prefs 'onboarded'`) atau `PermissionsPage` bila izin kurang dan `engine.hasPermissionsPage` → `start`). Build home HP apa adanya, memakai `engine.view`, `engine.devices`, notice card (dari desktop; `clearNotice`), drawer: Izin (bila `hasPermissionsPage`), Kacamata (`GlassesPage(bridge: engine.pairFeed, signedOut: _signInAgain)`), Pengaturan. `engine.view.signedOut` → `_signInAgain`. Login/profil/avatar pindahan apa adanya.
- [ ] **Step 2:** `onboarding.dart`: `_Onboarding` apa adanya, langkah izin dari `engine.setupSteps`, klip lewat `engine.play`, mulai Sora lewat `engine.start(session)`.
- [ ] **Step 3:** `settings.dart`: bagian bersama (Kacamata: `engine.linkText`; Asisten: kata panggilan, provider, "Bacakan jawaban"; Suara pemilik; Log) lalu `engine.extraSettings`. `PermissionsPage` pindahan.
- [ ] **Step 4:** `desktop.dart` → `DesktopChrome`: frame (pindahan dari `main.dart` builder), title bar di atas `child`, island (state dan logika jendela dari `_DesktopHomeState`, membaca `engine.view`; `child` disembunyikan saat island seperti sekarang).
- [ ] **Step 5:** `main.dart`: `final engine = Platform.isAndroid ? PhoneEngine() : DesktopEngine();`, `home: SoraHome(engine: engine)`, `builder: Platform.isAndroid ? null : (c, child) => DesktopChrome(engine: engine, child: child!)`.
- [ ] **Step 6: Verify** `dart analyze lib` tanpa error; `flutter test` lulus; `rg -n "Platform.isAndroid" app/lib` hanya di `main.dart`, `session.dart`, `engine_*.dart`.
- [ ] **Step 7: Verify di desktop** (`flutter run -d linux --dart-define-from-file=.env`, board di USB): login → onboarding (welcome, info, voice, glasses, done; tanpa izin) → home → ☰ Kacamata → daftar → Pasangkan → QR + preview. Island muncul saat jendela tidak fokus dan Sora bekerja.
- [ ] **Step 8: Commit** `App: one UI for phone and desktop`.

### Task 5: Responsif + hapus jalan pintas pairing

**Files:**
- Modify: `app/lib/glasses.dart`, `app/lib/settings.dart`
- Test: `app/test/glasses_test.dart`

**Interfaces:**
- Consumes: `PairFeed`.
- Produces: `PairingPage` tanpa `keepOpen`.

- [ ] **Step 1: Write the failing tests**

```dart
testWidgets('pairing_wide_side_by_side', (t) async {
  t.view.physicalSize = const Size(1000, 700); t.view.devicePixelRatio = 1;
  await t.pumpWidget(MaterialApp(home: PairingPage(bridge: _Feed(), signedOut: () {})));
  final qr = t.getCenter(find.text('QR muncul di sini'));
  final cam = t.getCenter(find.text('Yang dilihat kacamata'));
  expect(cam.dx, greaterThan(qr.dx));        // side by side
  expect(t.takeException(), isNull);
});
testWidgets('pairing_narrow_stacked', (t) async {
  t.view.physicalSize = const Size(400, 800); t.view.devicePixelRatio = 1;
  // same pump
  expect(cam.dy, greaterThan(qr.dy));
  expect(t.takeException(), isNull);
});
```
(`_Feed implements PairFeed` dengan dua `ValueNotifier(null)`.)

- [ ] **Step 2: Run** `flutter test test/glasses_test.dart` → FAIL (wide stacked).
- [ ] **Step 3: Implement:** `LayoutBuilder`; `maxWidth >= 720` → `Row` [QR | preview + status], konten dibatasi `ConstrainedBox(maxWidth: 640)` di `GlassesPage` dan `SettingsPage`. Hapus `keepOpen`.
- [ ] **Step 4: Run** → PASS.
- [ ] **Step 5: Commit** `App: responsive pairing, glasses and settings pages`.

### Task 6: Pemeriksaan akhir tahap 1

- [ ] **Step 1:** `rg -n "class _?(Settings|Onboarding|Login|ProfilePage|Permissions)\b" app/lib` → tiap kelas tepat satu.
- [ ] **Step 2:** Bandingkan daftar fitur Pengaturan desktop/HP sebelum (`git show HEAD~5:app/lib/desktop.dart`, `phone.dart`) dengan sesudah: semuanya ada.
- [ ] **Step 3:** Android: `flutter run -d <hp>` bila HP tersedia — login, onboarding, home, Kacamata. Bila HP tidak tersedia, catat "belum diuji di Android".
