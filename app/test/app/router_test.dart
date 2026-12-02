import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:sora/app/app_cubit.dart';
import 'package:sora/app/router.dart';

class _App extends Mock implements AppCubit {}

class _Context extends Mock implements BuildContext {}

class _State extends Mock implements GoRouterState {}

void main() {
  test('the glasses screens send the user home while the glasses are off sale', () {
    final app = _App();
    when(() => app.stream).thenAnswer((_) => const Stream<AppState>.empty());
    final router = appRouter(app);
    for (final at in ['/glasses', '/glasses/pair']) {
      final match = router.configuration.findMatch(Uri.parse(at));
      // the page is inside the shell's match
      final inner = match.matches.last;
      final route = (inner is ShellRouteMatch ? inner.matches.last : inner).route;
      expect(route, isA<GoRoute>(), reason: at);
      expect((route as GoRoute).redirect, isNotNull, reason: at);
      expect(route.redirect!(_Context(), _State()), '/', reason: at);
    }
  });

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
