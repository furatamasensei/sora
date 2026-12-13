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

  test('every signed-in page sits on home, so back returns there and never closes the app', () {
    final app = _App();
    when(() => app.stream).thenAnswer((_) => const Stream<AppState>.empty());
    final router = appRouter(app);
    for (final at in ['/agenda', '/todo', '/todo/list', '/notes/edit', '/finance', '/settings', '/integrations/x', '/search', '/notifications', '/memory']) {
      final shell = router.configuration.findMatch(Uri.parse(at)).matches.first as ShellRouteMatch;
      expect((shell.matches.first.route as GoRoute).path, '/', reason: at);
      expect(shell.matches.length, greaterThan(1), reason: at);
    }
  });
}
