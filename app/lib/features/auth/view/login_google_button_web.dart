// A browser: Google's SDK forbids the app's own button, so the page shows the button Google renders and listens for
// the account it reports (google_sign_in_web's documented web flow).
import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:google_sign_in_web/web_only.dart' as web;
import 'package:material_ui/material_ui.dart';

import '../bloc/login_cubit.dart';
import '../data/auth_repository.dart';
import '../data/google_auth.dart';

class LoginGoogleButton extends StatefulWidget {
  const LoginGoogleButton({super.key});

  @override
  State<LoginGoogleButton> createState() => _LoginGoogleButtonState();
}

class _LoginGoogleButtonState extends State<LoginGoogleButton> {
  StreamSubscription<GoogleIdentity>? _events;
  bool _ready = false;

  // One configuration for as long as its inputs hold: Google's button lives in the page's DOM, and a new key there
  // would tear it down mid sign-in.
  web.GSIButtonConfiguration? _config;
  double? _width;
  Brightness? _brightness;
  String? _locale;

  @override
  void initState() {
    super.initState();
    unawaited(_prepare());
  }

  Future<void> _prepare() async {
    final auth = context.read<AuthRepository>();
    try {
      await auth.prepareSignIn();
    } catch (e) {
      debugPrint('masuk Google gagal disiapkan: $e'); // l10n-ignore: log line, not shown
      if (mounted) context.read<LoginCubit>().signInFailed(e);
      return;
    }
    if (!mounted) return;
    _events = auth.signInEvents?.listen(
      (id) {
        if (mounted) unawaited(context.read<LoginCubit>().signedInWith(id));
      },
      onError: (Object e) {
        if (mounted) context.read<LoginCubit>().signInFailed(e);
      },
    );
    setState(() => _ready = true);
  }

  @override
  void dispose() {
    unawaited(_events?.cancel());
    super.dispose();
  }

  web.GSIButtonConfiguration _configuration(BuildContext context, double maxWidth) {
    final width = maxWidth.isFinite && maxWidth < 400 ? maxWidth : 400.0;
    final brightness = Theme.of(context).brightness;
    final locale = Localizations.localeOf(context).languageCode;
    if (_config == null || width != _width || brightness != _brightness || locale != _locale) {
      _width = width;
      _brightness = brightness;
      _locale = locale;
      _config = web.GSIButtonConfiguration(
        type: web.GSIButtonType.standard,
        // the app is black in its dark look: a black button would have no edge there
        theme: brightness == Brightness.dark ? web.GSIButtonTheme.outline : web.GSIButtonTheme.filledBlack,
        size: web.GSIButtonSize.large,
        text: web.GSIButtonText.signinWith,
        // the app's own buttons are pills (theme.dart): Google's button takes the same shape
        shape: web.GSIButtonShape.pill,
        minimumWidth: width,
        locale: locale,
      );
    }
    return _config!;
  }

  @override
  Widget build(BuildContext context) {
    if (!_ready) return const SizedBox(height: 40);
    return LayoutBuilder(
      builder: (context, c) => Align(
        alignment: Alignment.center,
        child: web.renderButton(configuration: _configuration(context, c.maxWidth)),
      ),
    );
  }
}
