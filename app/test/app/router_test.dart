import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mocktail/mocktail.dart';
import 'package:sora/app/app_cubit.dart';
import 'package:sora/app/router.dart';

class _App extends Mock implements AppCubit {}

void main() {
  test('every page of the signed-in app sits in the shell that holds the menu panel', () {
    final app = _App();
    when(() => app.stream).thenAnswer((_) => const Stream<AppState>.empty());
    final router = appRouter(app);
    for (final at in ['/', '/agenda', '/todo', '/todo/list', '/notes', '/finance', '/settings', '/profile', '/integrations/x', '/search', '/notifications']) {
      final match = router.configuration.findMatch(Uri.parse(at));
      expect(match.matches.first.route, isA<ShellRoute>(), reason: at);
    }
    expect(router.configuration.findMatch(Uri.parse('/login')).matches.first.route, isNot(isA<ShellRoute>()));
  });

  test('the 11 sidebar workspaces sit in StatefulShellRoute.indexedStack while detail/utility routes are outer shell siblings', () {
    final app = _App();
    when(() => app.stream).thenAnswer((_) => const Stream<AppState>.empty());
    final router = appRouter(app);
    for (final at in ['/', '/agenda', '/todo', '/notes', '/finance', '/library', '/integrations', '/automations', '/archive', '/profile', '/settings']) {
      final shell = router.configuration.findMatch(Uri.parse(at)).matches.first as ShellRouteMatch;
      expect(shell.matches.first.route, isA<StatefulShellRoute>(), reason: at);
    }
    for (final at in ['/search', '/notifications', '/todo/list', '/notes/edit', '/integrations/x', '/memory']) {
      final shell = router.configuration.findMatch(Uri.parse(at)).matches.first as ShellRouteMatch;
      expect(shell.matches.first.route, isNot(isA<StatefulShellRoute>()), reason: at);
    }
  });
}
