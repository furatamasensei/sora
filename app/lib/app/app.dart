import 'dart:async';

import '../core/debug_log.dart';
import '../core/platform.dart';
import '../core/widgets/debug_panel.dart';

import 'package:intl/intl.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../features/assistant/bloc/engine_cubit.dart';
import '../features/assistant/engine/engine_texts.dart';
import '../features/desktop/chrome.dart';
import '../features/update/update_gate.dart';
import '../l10n/l10n.dart';
import '../l10n/native_text.dart';
import 'app_cubit.dart';
import 'flutter_material.dart';
import 'router.dart';
import 'services.dart';
import 'theme.dart';
import 'locale_cubit.dart';
import 'theme_cubit.dart';
import 'week_start_cubit.dart';

/// The app: services and cubits at the top of the tree, the router below them.
class SoraApp extends StatefulWidget {
  const SoraApp({super.key, required this.services});
  final Services services;

  @override
  State<SoraApp> createState() => _SoraAppState();
}

class _SoraAppState extends State<SoraApp> {
  Services get s => widget.services;
  late final AppCubit _app = AppCubit(
    auth: s.auth,
    settings: s.settings,
    todo: s.todo,
    automations: s.automations,
    agenda: s.agenda,
    notes: s.notes,
    memory: s.memory,
    byok: s.byok,
    finance: s.finance,
    meds: s.meds,
    calendar: s.calendar,
    integrations: s.integrations,
    connectors: s.connectors,
    sessions: s.sessions,
    library: s.library,
    engine: s.engine,
    subscription: s.subscription,
    referral: s.referral,
    analytics: s.analytics,
  );
  late final EngineCubit _engine = EngineCubit(s.engine);
  /// Refreshes stale repositories in the background on resume (and logs lifecycle transitions in debug builds).
  late final AppLifecycleListener _life;
  late final GoRouter _router = appRouter(_app, store: s.store, analytics: s.analytics);
  final _messenger = GlobalKey<ScaffoldMessengerState>();

  @override
  void initState() {
    super.initState();
    _life = AppLifecycleListener(
      onStateChange: (state) {
        if (kDebugMode) debugLog('app', 'lifecycle: ${state.name}');
      },
      onResume: _app.refreshStale,
    );
    // a refused session anywhere (an old token after a server update) is renewed with no UI when possible
    s.api.onUnauthorized = () => unawaited(_app.sessionRefused());
    // a past-due (refunded, on hold) account → the plans screen; the period's quota used up → said once, plainly
    s.api.onUnsubscribed = () {
      s.analytics.event('refused', {'reason': 'subscription'});
      _app.unsubscribed();
    };
    s.api.onQuota = (reset) {
      s.analytics.event('refused', {'reason': 'quota'});
      _messenger.currentState?.showSnackBar(
        SnackBar(content: Text(nativeText(engineTexts, 'error.quota|${reset ?? ''}'))),
      );
    };
    // a Free account's day is over: said plainly, with the way to the plans
    s.api.onDailyLimit = (reset, kind) {
      s.analytics.event('refused', {'reason': 'daily_limit'});
      final sheet = _messenger.currentState;
      final context = sheet?.context;
      if (sheet == null || context == null) return;
      sheet.showSnackBar(
        SnackBar(
          content: Text(context.l10n.planDailyLimitBody),
          action: SnackBarAction(label: context.l10n.planSeePlans, onPressed: () => _router.go('/plan')),
        ),
      );
    };
    // the engine asks for permissions through this route and waits for the answer (the keys are capability keys,
    // which hold spaces and parentheses)
    s.engine.askPage = (keys) => _router.push<bool>('/permission?keys=${keys.map(Uri.encodeQueryComponent).join(',')}');
    s.engine.openChat = () {
      if (_app.state.phase != AppPhase.ready) return false;
      _router.go('/');
      return true;
    };
    s.engine.openCamera = () {
      if (_app.state.phase != AppPhase.ready) return false;
      _router.push('/camera');
      return true;
    };
    _app.start();
  }

  @override
  void dispose() {
    _life.dispose();
    _router.dispose();
    _engine.close();
    _app.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => MultiRepositoryProvider(
    providers: [
      RepositoryProvider.value(value: s.auth),
      RepositoryProvider.value(value: s.calendar),
      RepositoryProvider.value(value: s.integrations),
      RepositoryProvider.value(value: s.connectors),
      RepositoryProvider.value(value: s.todo),
      RepositoryProvider.value(value: s.automations),
      RepositoryProvider.value(value: s.agenda),
      RepositoryProvider.value(value: s.notes),
      RepositoryProvider.value(value: s.library),
      RepositoryProvider.value(value: s.referral),
      RepositoryProvider.value(value: s.memory),
      RepositoryProvider.value(value: s.byok),
      RepositoryProvider.value(value: s.finance),
      RepositoryProvider.value(value: s.meds),
      RepositoryProvider.value(value: s.sessions),
      RepositoryProvider.value(value: s.sheets),
      RepositoryProvider.value(value: s.subscription),
      RepositoryProvider.value(value: s.analytics),
    ],
    child: MultiBlocProvider(
      providers: [
        BlocProvider.value(value: _app),
        BlocProvider.value(value: _engine),
        BlocProvider(create: (_) => ThemeCubit()),
        BlocProvider(create: (_) => LocaleCubit()),
        BlocProvider(create: (_) => WeekStartCubit()),
      ],
      // Rust says the session was refused (an AI call got a 401): renew it, else sign in again
      child: BlocListener<EngineCubit, EngineState>(
        listenWhen: (a, b) => (b.view?.signedOut ?? false) && !(a.view?.signedOut ?? false),
        listener: (context, _) => unawaited(_app.sessionRefused()),
        child: BlocListener<AppCubit, AppState>(
          listenWhen: (a, b) => a.phase != b.phase || a.profile?.email != b.profile?.email,
          listener: (context, b) => debugLog('app', 'fase: ${b.phase.name}${b.profile == null ? '' : ' ${b.profile!.email}'}'),
          child: Builder(
          builder: (context) => MaterialApp.router(
            title: 'Sora',
            debugShowCheckedModeBanner: kDebugMode,
            themeMode: context.watch<ThemeCubit>().state,
            locale: context.watch<LocaleCubit>().state,
            supportedLocales: appLocales,
            theme: lightTheme,
            darkTheme: darkTheme,
            routerConfig: _router,
            scaffoldMessengerKey: _messenger,
            // One UI everywhere; a computer wraps it in its own window frame, title bar and island.
            localizationsDelegates: flutterMaterialDelegates,
            builder: (context, child) {
              // what the app shows is what the server's own lines follow (chat body `lang`)
              Intl.defaultLocale = Localizations.localeOf(context).languageCode;
              return EngineTextsScope(
              child: DebugPanel(
                child: withFlutterMaterial(
                  context,
                  isAndroid
                      ? UpdateGate(updater: s.updater!, child: child!)
                      : isWeb
                      ? child!
                      : DesktopChrome(engine: s.engine, child: child!),
                ),
              ),
            );
            },
          ),
        ),
        ),
      ),
    ),
  );
}
