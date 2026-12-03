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
    for (final at in ['/', '/agenda', '/todo', '/todo/list', '/notes', '/finance', '/settings', '/profile', '/integrations/x']) {
      final match = router.configuration.findMatch(Uri.parse(at));
      expect(match.matches.first.route, isA<ShellRoute>(), reason: at);
    }
    expect(router.configuration.findMatch(Uri.parse('/login')).matches.first.route, isNot(isA<ShellRoute>()));
  });
}
