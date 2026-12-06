// Every screen and how to get there. Top-level redirects follow the app cubit's phase: no session → login, first use
// → onboarding, an account set up elsewhere → its sync screen, otherwise home and the pages off it.
import 'dart:async';

import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../features/agenda/view/agenda_page.dart';
import '../features/auth/view/login_page.dart';
import '../features/auth/view/profile_page.dart';
import '../features/auth/view/qr_login_page.dart';
import '../features/auth/view/scan_login_page.dart';
import '../features/automations/view/automations_page.dart';
import '../features/byok/view/byok_page.dart';
import '../features/chat/view/archive_page.dart';
import '../features/finance/view/finance_page.dart';
import '../features/home/view/home_page.dart';
import '../features/home/view/home_shell.dart';
import '../features/home/view/syncing_page.dart';
import '../features/integrations/view/connector_detail_page.dart';
import '../features/integrations/view/integration_detail_page.dart';
import '../features/integrations/view/integrations_page.dart';
import '../features/library/view/library_page.dart';
import '../features/memory/view/instructions_page.dart';
import '../features/memory/view/memory_page.dart';
import '../features/notes/view/note_editor_page.dart';
import '../features/notes/view/notes_page.dart';
import '../features/onboarding/view/onboarding_page.dart';
import '../features/onboarding/view/permission_page.dart';
import '../features/referral/view/referral_page.dart';
import '../features/reminders/view/notifications_page.dart';
import '../features/search/view/search_page.dart';
import '../features/settings/view/permissions_page.dart';
import '../features/settings/view/settings_page.dart';
import '../core/analytics.dart';
import '../core/debug_log.dart';
import '../features/subscription/data/play_store.dart';
import '../features/subscription/view/credits_page.dart';
import '../features/subscription/view/subscribe_page.dart';
import '../features/todo/view/todo_list_page.dart';
import '../features/todo/view/todo_lists_page.dart';
import '../features/todo/view/todo_task_page.dart';
import '../features/viewer/viewer_cubit.dart';
import '../features/viewer/viewer_panel.dart';
import 'app_cubit.dart';

/// Where each phase lives; null: any page of the signed-in app.
String? _home(AppPhase p) => switch (p) {
  AppPhase.starting => '/starting',
  AppPhase.signedOut => '/login',
  AppPhase.syncing => '/syncing',
  AppPhase.subscribe => '/subscribe',
  AppPhase.onboarding => '/onboarding',
  AppPhase.ready => null,
};

/// `store`: Google Play on Android, for the subscribe screen; null on a computer.
GoRouter appRouter(AppCubit app, {SubscriptionStore? store, Analytics analytics = const NoAnalytics()}) => GoRouter(
  initialLocation: '/starting',
  // a screen_view per page (Google Analytics on Android)
  observers: [?analytics.screens, DebugNavObserver()],
  refreshListenable: _StreamListenable(app.stream),
  redirect: (context, state) {
    final at = state.matchedLocation;
    final phase = app.state.phase;
    // the computer's QR sign-in sits on top of the login page; pairing can be opened from onboarding
    if (phase == AppPhase.signedOut && at == '/login/qr') return null;
    final want = _home(phase);
    if (want != null) return at == want ? null : want;
    return const {'/starting', '/login', '/syncing', '/subscribe', '/onboarding'}.contains(at) ? '/' : null;
  },
  routes: [
    GoRoute(path: '/starting', builder: (_, _) => const Scaffold()),
    GoRoute(path: '/syncing', builder: (_, _) => const SyncingPage()),
    GoRoute(
      path: '/subscribe',
      builder: (_, _) => PopScope(canPop: false, child: SubscribePage(store: store)),
    ),
    GoRoute(
      path: '/onboarding',
      builder: (_, _) => const PopScope(canPop: false, child: Onboarding()),
    ),
    // the explanation before a phone permission is asked, over whatever page the action came from (it answers yes/no)
    GoRoute(
      path: '/permission',
      builder: (_, s) => PermissionPage(
        keys: (s.uri.queryParameters['keys'] ?? '').split(',').where((k) => k.isNotEmpty).toList(),
      ),
    ),
    GoRoute(
      path: '/login',
      // no way past the sign-in page: no back gesture, it only closes with a session
      builder: (_, _) => const PopScope(canPop: false, child: LoginPage()),
      routes: [GoRoute(path: 'qr', builder: (_, _) => const QrLoginPage())],
    ),
    // The signed-in app: on a wide window the menu panel stays beside whichever page is open. The pages are siblings
    // of home (same URLs as before), so the panel opens them with `go` and they show no back button; on a narrow
    // window the shell adds nothing and they are pushed over home as ever.
    ShellRoute(
      builder: (_, state, child) => HomeShell(location: state.uri.path, child: child),
      routes: [
        GoRoute(path: '/', builder: (_, _) => const HomePage()),
        GoRoute(path: '/profile', builder: (_, _) => const ProfilePage()),
        GoRoute(path: '/permissions', builder: (_, _) => const PermissionsPage()),
        GoRoute(path: '/settings', builder: (_, _) => const SettingsPage()),
        GoRoute(path: '/memory', builder: (_, _) => const MemoryPage()),
        GoRoute(path: '/keys', builder: (_, _) => const ByokPage()),
        GoRoute(path: '/instructions', builder: (_, _) => const InstructionsPage()),
        GoRoute(path: '/credits', builder: (_, _) => const CreditsPage()),
        GoRoute(path: '/referral', builder: (_, _) => const ReferralPage()),
        // the plans page, opened from the menu, profile and settings (no gate: Free is a plan)
        GoRoute(path: '/plan', builder: (_, _) => SubscribePage(store: store, embedded: true)),
        GoRoute(path: '/archive', builder: (_, _) => const ArchivePage()),
        GoRoute(path: '/link-computer', builder: (_, _) => const ScanLoginPage()),
        GoRoute(
          path: '/agenda',
          // from a search result or a reminder: that day, and the event itself on it
          builder: (_, s) => AgendaPage(initialDate: s.extra is DateTime ? s.extra! as DateTime : null),
        ),
        GoRoute(path: '/search', builder: (_, _) => const SearchPage()),
        GoRoute(path: '/notifications', builder: (_, _) => const NotificationsPage()),
        GoRoute(path: '/todo', builder: (_, _) => const TodoListsPage()),
        GoRoute(
          path: '/todo/list',
          builder: (_, s) => TodoListPage(args: s.extra! as TodoListPageArgs),
        ),
        GoRoute(
          path: '/todo/task',
          builder: (_, s) => TodoTaskPage(args: s.extra! as TodoTaskArgs),
        ),
        GoRoute(path: '/library', builder: (_, _) => const LibraryPage()),
        GoRoute(path: '/notes', builder: (_, _) => const NotesPage()),
        GoRoute(
          path: '/notes/edit',
          builder: (_, s) => NoteEditorPage(args: s.extra! as NoteEditorArgs),
        ),
        GoRoute(path: '/finance', builder: (_, _) => const FinancePage()),
        GoRoute(path: '/automations', builder: (_, _) => const AutomationsPage()),
        GoRoute(path: '/integrations', builder: (_, _) => const IntegrationsPage()),
        // the other apps and servers the user connects (before /integrations/:id so "connectors" is not read as a tool)
        GoRoute(
          path: '/integrations/connectors/:id',
          builder: (_, s) => ConnectorDetailPage(id: s.pathParameters['id']!),
        ),
        GoRoute(path: '/integrations/:id', builder: (_, s) => IntegrationDetailPage(toolId: s.pathParameters['id']!)),
        // a file card on a phone: the viewer as a page of its own (wide windows keep it beside the chat)
        GoRoute(
          path: '/file',
          builder: (_, s) => ViewerPage(file: s.extra is ViewerFile ? s.extra! as ViewerFile : null),
        ),
      ],
    ),
  ],
);

/// A cubit's stream as the router's refresh signal.
class _StreamListenable extends ChangeNotifier {
  _StreamListenable(Stream<Object?> s) {
    _sub = s.listen((_) => notifyListeners());
  }
  late final StreamSubscription<Object?> _sub;

  @override
  void dispose() {
    _sub.cancel();
    super.dispose();
  }
}
