import 'dart:io' show Platform;

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../features/assistant/bloc/engine_cubit.dart';
import '../features/desktop/desktop_chrome.dart';
import 'app_cubit.dart';
import 'flutter_material.dart';
import 'router.dart';
import 'services.dart';
import 'theme.dart';
import 'theme_cubit.dart';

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
    agenda: s.agenda,
    notes: s.notes,
    finance: s.finance,
    engine: s.engine,
  );
  late final EngineCubit _engine = EngineCubit(s.engine);
  late final GoRouter _router = appRouter(_app);

  @override
  void initState() {
    super.initState();
    // a refused session anywhere signs in again
    s.api.onUnauthorized = _app.signOut;
    _app.start();
  }

  @override
  void dispose() {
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
      RepositoryProvider.value(value: s.todo),
      RepositoryProvider.value(value: s.agenda),
      RepositoryProvider.value(value: s.notes),
      RepositoryProvider.value(value: s.finance),
      RepositoryProvider.value(value: s.glasses),
      RepositoryProvider.value(value: s.sessions),
    ],
    child: MultiBlocProvider(
      providers: [
        BlocProvider.value(value: _app),
        BlocProvider.value(value: _engine),
        BlocProvider(create: (_) => ThemeCubit()),
      ],
      // Rust says the session was refused (an AI call got a 401): sign in again
      child: BlocListener<EngineCubit, EngineState>(
        listenWhen: (a, b) => (b.view?.signedOut ?? false) && !(a.view?.signedOut ?? false),
        listener: (context, _) => _app.signOut(),
        child: BlocBuilder<ThemeCubit, ThemeMode>(
          builder: (context, mode) => MaterialApp.router(
            title: 'Fenan',
            debugShowCheckedModeBanner: false,
            themeMode: mode,
            theme: lightTheme,
            darkTheme: darkTheme,
            routerConfig: _router,
            // One UI everywhere; a computer wraps it in its own window frame, title bar and island.
            localizationsDelegates: flutterMaterialDelegates,
            builder: (context, child) => withFlutterMaterial(
              context,
              Platform.isAndroid ? child! : DesktopChrome(engine: s.engine, child: child!),
            ),
          ),
        ),
      ),
    ),
  );
}
