// Sora's home on every device: sign-in, first-use onboarding, then the orb with its menu. What differs per platform
// (permissions, the link to the glasses, the brain) comes from the `Engine`.
import 'dart:async';
import 'dart:io' show Platform;

import 'package:google_sign_in/google_sign_in.dart' show GoogleSignInException, GoogleSignInExceptionCode;
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tabler_icons_plus/tabler_icons_plus.dart';

import 'common.dart';
import 'engine.dart';
import 'glasses.dart';
import 'onboarding.dart';
import 'qr_login.dart';
import 'session.dart';
import 'lists.dart';
import 'settings.dart';
import 'settings_sync.dart';
import 'voice_glow.dart';
import 'voice_ring.dart';

/// Wider than this, the layout is a computer's (bigger orb, pages kept to a readable width).
const wideLayout = 720.0;

/// The orb's size for this screen.
double orbSize(BuildContext context) => MediaQuery.sizeOf(context).width >= wideLayout ? 240 : 200;

class SoraHome extends StatefulWidget {
  const SoraHome({super.key, required this.engine});
  final Engine engine;

  @override
  State<SoraHome> createState() => SoraHomeState();
}

class SoraHomeState extends State<SoraHome> {
  Engine get engine => widget.engine;

  /// The signed-in session token (account calls go through the Sorarin server with it).
  String? session;
  Profile? profile_;
  bool _signingIn = false;

  /// False until onboarding (or the launch check) is done: the main screen never shows before it.
  bool _ready = false;

  /// The account already set this device up (a voiceprint came from another device): show the sync screen
  /// instead of onboarding while it is applied.
  bool _syncing = false;

  @override
  void initState() {
    super.initState();
    engine.addListener(_onView);
    _boot();
  }

  @override
  void dispose() {
    engine.removeListener(_onView);
    super.dispose();
  }

  void _onView() {
    if (engine.view?.signedOut ?? false) unawaited(signInAgain());
    if (mounted) setState(() {});
  }

  /// The session is gone (signed out, or refused by the server): sign in again, then hand Sora the new token.
  Future<void> signInAgain() async {
    if (_signingIn) return;
    _signingIn = true;
    try {
      await signOut();
      if (!mounted) return;
      final t = await Navigator.push<String>(
        context,
        MaterialPageRoute(builder: (_) => const PopScope(canPop: false, child: LoginPage())),
      );
      session = t;
      if (t != null) engine.session(t);
      final p = await profile();
      if (mounted) setState(() => profile_ = p);
    } finally {
      _signingIn = false; // a failure here must not block every later sign-in
    }
  }

  /// First use goes through onboarding (permissions each with its reason first: Google Play's prominent-disclosure
  /// rule). Starts Sora once what it needs may be used.
  Future<void> _boot() async {
    session = await savedSession();
    if (session == null && mounted) {
      // no way past the sign-in page: no back gesture, it only closes with a session
      session = await Navigator.push<String>(
        context,
        MaterialPageRoute(builder: (_) => const PopScope(canPop: false, child: LoginPage())),
      );
    }
    unawaited(profile().then((p) => mounted ? setState(() => profile_ = p) : null));
    await engine.refreshPermissions();
    final prefs = await SharedPreferences.getInstance();
    final first = prefs.getBool('onboarded') != true;
    if (mounted && first && session != null) setState(() => _syncing = true);
    // set up on another device already: its voiceprint is used here, no recording again
    final synced = await pullSettings();
    final vp = synced?['voiceprint'];
    final inherited = vp is String && vp.isNotEmpty;
    if (inherited) engine.setVoiceprint(vp);
    if (mounted && first && !inherited) {
      setState(() => _syncing = false); // no account setup to bring over: the first-run flow takes over
      engine.holdStart = true;
      // no back gesture: the last step's button is the only way to the home screen
      await Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => PopScope(canPop: false, child: Onboarding(home: this)),
        ),
      );
      engine.holdStart = false;
    } else if (mounted && engine.setupSteps.isNotEmpty) {
      // shortcut: later launches reopen it while anything is missing; remember "Lanjut" if that nags
      await Navigator.push(context, MaterialPageRoute(builder: (_) => PermissionsPage(engine: engine)));
    }
    if (first) await prefs.setBool('onboarded', true);
    if (mounted) setState(() => _ready = true);
    if (session != null) await engine.start(session!);
    final speak = synced?['speak'];
    if (speak is bool) engine.setSpeak(speak);
    if (_syncing) {
      // applying the account is often instant: keep the screen long enough to read, not a blink
      await Future<void>.delayed(const Duration(milliseconds: 900));
      if (mounted) setState(() => _syncing = false);
    }
  }

  void _push(Widget page) => Navigator.push(context, MaterialPageRoute(builder: (_) => page));

  @override
  Widget build(BuildContext context) {
    final v = engine.view;
    final t = Theme.of(context).textTheme;
    final size = orbSize(context);
    // The account was already set up on another device: no onboarding, just the sync screen while it is applied.
    if (_syncing) {
      return Scaffold(
        body: SafeArea(
          child: OrbWithText(
            orb: VoiceRing(state: VoiceRingState.processing, level: engine.voiceLevel, size: size),
            children: [
              Text('Menyiapkan Sora dari akunmu…', style: t.bodyLarge),
              SizedBox(
                width: 220,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(2),
                  child: const LinearProgressIndicator(minHeight: 3),
                ),
              ),
            ],
          ),
        ),
      );
    }
    // Mandatory voice setup gets its own page: nothing else until the owner's voice is recorded.
    if (v != null && v.enrollStep > 0 && v.aiMissing.isEmpty) {
      return Scaffold(
        body: SafeArea(
          child: OrbWithText(
            orb: VoiceRing(state: VoiceRingState.listening, level: engine.voiceLevel, size: size),
            children: [
              if (engine.showHeard) Transcript(v.heard, v.heardId),
              Text('Rekam suara ${v.enrollStep}/${v.enrollTotal}: ucapkan', style: t.bodyLarge),
              Text('"${v.enrollLine}"', style: t.titleLarge, textAlign: TextAlign.center),
              if (!v.ear) Text('menyiapkan mikrofon…', style: t.bodySmall),
            ],
          ),
        ),
      );
    }
    if (!_ready) return const Scaffold();
    return Scaffold(
      drawer: Drawer(
        child: SafeArea(
          child: ListView(
            children: [
              ListTile(
                leading: const Icon(TablerIcons.shieldCheck),
                title: const Text('Perangkat & izin'),
                onTap: () {
                  Navigator.pop(context);
                  _push(PermissionsPage(engine: engine));
                },
              ),
              ListTile(
                leading: const Icon(TablerIcons.checklist),
                title: const Text('To-do'),
                onTap: () {
                  Navigator.pop(context);
                  _push(const ListsPage());
                },
              ),
              ListTile(
                leading: const Icon(TablerIcons.notes),
                title: const Text('Catatan'),
                onTap: () {
                  Navigator.pop(context);
                  _push(const NotesPage());
                },
              ),
              ListTile(
                leading: const Icon(TablerIcons.eyeglass),
                title: const Text('Kacamata'),
                onTap: () {
                  Navigator.pop(context);
                  _push(GlassesPage(bridge: engine.pairFeed, signedOut: signInAgain));
                },
              ),
              if (Platform.isAndroid)
                ListTile(
                  leading: const Icon(TablerIcons.deviceDesktop),
                  title: const Text('Tautkan komputer'),
                  onTap: () {
                    Navigator.pop(context);
                    _push(const ScanLoginPage());
                  },
                ),
              ListTile(
                leading: const Icon(TablerIcons.settings),
                title: const Text('Pengaturan'),
                onTap: () {
                  Navigator.pop(context);
                  _push(SettingsPage(engine: engine));
                },
              ),
            ],
          ),
        ),
      ),
      body: SafeArea(
        child: Stack(
          children: [
            Positioned.fill(
              child: IgnorePointer(
                child: VoiceGlow(level: engine.micLevel, active: () => engine.addressed),
              ),
            ),
            OrbWithText(
              orb: VoiceRing(state: engine.ringState, level: engine.voiceLevel, size: size),
              children: [
                if (v != null && engine.showHeard) Transcript(v.heard, v.heardId),
                if (v != null && v.listen == 'busy' && !engine.speaking && v.activity.isNotEmpty)
                  Shimmer(child: Text(v.activity, style: t.bodyLarge)),
                if (v != null && v.aiMissing.isNotEmpty) Text(v.aiHint, textAlign: TextAlign.center),
                if (engine.blocked.isNotEmpty) Text(engine.blocked, textAlign: TextAlign.center),
                if (v != null && v.aiMissing.isEmpty && engine.glassesListening)
                  Text('Kacamata yang mendengarkan', style: t.bodySmall),
              ],
            ),
            Positioned(
              left: 8,
              top: 8,
              // Builder: openDrawer needs a context under this Scaffold
              child: Builder(
                builder: (ctx) => IconButton(
                  tooltip: 'Menu',
                  icon: const Icon(TablerIcons.menu2, size: 20),
                  onPressed: () => Scaffold.of(ctx).openDrawer(),
                ),
              ),
            ),
            Positioned(
              right: 8,
              top: 8,
              child: IconButton(
                tooltip: 'Profil',
                icon: Avatar(profile_, radius: 18),
                onPressed: () => _push(ProfilePage(home: this)),
              ),
            ),
            if (v != null && v.notice.isNotEmpty)
              Positioned(
                top: 56,
                left: 16,
                right: 16,
                child: Card(
                  color: Theme.of(context).colorScheme.errorContainer,
                  child: ListTile(
                    leading: const Icon(TablerIcons.alertCircle),
                    title: Text(v.notice),
                    trailing: IconButton(icon: const Icon(TablerIcons.x), onPressed: engine.clearNotice),
                  ),
                ),
              ),
            const Positioned(left: 24, bottom: 18, child: ThemeSwitch()),
            Positioned(
              right: 32,
              bottom: 32,
              child: Row(
                spacing: 21,
                children: [
                  for (final d in engine.devices) DeviceIcon(icon: d.icon, label: d.label, on: d.on, detail: d.detail),
                ],
              ),
            ),
            // full width bar: left+right, never a fixed width, or GTK reports the window as that wide
            if (v != null)
              Positioned(
                left: 8,
                right: 8,
                bottom: 84, // clears the theme switch (bottom 18) and the device row (bottom 32)
                child: IgnorePointer(
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.72),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      v.log.take(6).join('\n'),
                      maxLines: 6,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontFamily: 'monospace', fontSize: 10, height: 1.35, color: Colors.white70),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Sign-in page: the only way into the app; closes with the session token.
class LoginPage extends StatefulWidget {
  const LoginPage({super.key});

  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  bool _busy = false;
  String _error = '';

  Future<void> _signIn() async {
    setState(() {
      _busy = true;
      _error = '';
    });
    // the browser sign-in's "Batal" shows once it is waiting
    Future<void>.delayed(const Duration(milliseconds: 300), () => mounted ? setState(() {}) : null);
    try {
      final token = await signInWithGoogle();
      if (mounted) Navigator.pop(context, token);
    } on GoogleSignInException catch (e) {
      // closing Google's picker is not an error
      final quiet = e.code == GoogleSignInExceptionCode.canceled || e.code == GoogleSignInExceptionCode.interrupted;
      if (mounted) setState(() => _error = quiet ? '' : 'Gagal masuk: ${e.description ?? e.code.name}');
    } catch (e) {
      if (mounted) setState(() => _error = 'Gagal masuk: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// The computer's other way in: the signed-in phone scans a QR.
  Future<void> _qr() async {
    final token = await Navigator.push<String>(context, MaterialPageRoute(builder: (_) => const QrLoginPage()));
    if (token != null && mounted) Navigator.pop(context, token);
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            // a short window scrolls instead of overflowing; a tall one still pins the button to the bottom
            child: CustomScrollView(
              slivers: [
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(32, 48, 32, 32),
                    child: Column(
                      children: [
                        VoiceRing(state: VoiceRingState.idle, level: () => 0, size: orbSize(context)),
                        const SizedBox(height: 40),
                        Text('Sora', style: t.headlineSmall),
                        const SizedBox(height: 12),
                        Text('Masuk untuk mulai memakai Sora.', style: t.bodyLarge, textAlign: TextAlign.center),
                        const Spacer(),
                        if (_error.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 12),
                            child: Text(
                              _error,
                              textAlign: TextAlign.center,
                              style: t.bodySmall?.copyWith(color: Theme.of(context).colorScheme.error),
                            ),
                          ),
                        SizedBox(
                          width: double.infinity,
                          child: FilledButton.icon(
                            onPressed: _busy ? null : _signIn,
                            icon: const Icon(TablerIcons.brandGoogle, size: 20),
                            label: Text(_busy ? 'Masuk…' : 'Masuk dengan Google'),
                          ),
                        ),
                        // a computer signs in in the browser: closing that tab must not leave this waiting
                        if (_busy && signInCancellable) TextButton(onPressed: cancelSignIn, child: const Text('Batal')),
                        if (!Platform.isAndroid) ...[
                          const SizedBox(height: 12),
                          SizedBox(
                            width: double.infinity,
                            child: OutlinedButton.icon(
                              onPressed: _busy ? null : _qr,
                              icon: const Icon(TablerIcons.qrcode, size: 20),
                              label: const Text('Masuk dengan QR'),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The account's Google photo, or its initial while there is none.
class Avatar extends StatelessWidget {
  const Avatar(this.p, {super.key, required this.radius});
  final Profile? p;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    final photo = p?.photo;
    return CircleAvatar(
      radius: radius,
      backgroundColor: c.surfaceContainerHighest,
      foregroundImage: photo == null ? null : NetworkImage(photo),
      child: p == null
          ? Icon(TablerIcons.user, size: radius)
          : Text(p!.name.characters.first.toUpperCase(), style: TextStyle(fontSize: radius * 0.9)),
    );
  }
}

/// Profile: who is signed in, and signing out.
class ProfilePage extends StatelessWidget {
  const ProfilePage({super.key, required this.home});
  final SoraHomeState home;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final p = home.profile_;
    return Scaffold(
      appBar: AppBar(title: const Text('Profil')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(32, 24, 32, 32),
            child: Column(
              children: [
                Avatar(p, radius: 44),
                const SizedBox(height: 16),
                if (p != null) Text(p.name, style: t.titleLarge, textAlign: TextAlign.center),
                if (p != null) Text(p.email, style: t.bodyMedium, textAlign: TextAlign.center),
                const Spacer(),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton(
                    onPressed: () {
                      Navigator.pop(context);
                      home.signInAgain();
                    },
                    child: const Text('Keluar'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
