import 'package:flutter_test/flutter_test.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:mocktail/mocktail.dart';
import 'package:sora/features/auth/bloc/login_cubit.dart';
import 'package:sora/features/auth/data/auth_repository.dart';
import 'package:sora/features/auth/data/profile.dart';

class MockAuth extends Mock implements AuthRepository {}

void main() {
  const account = (idToken: 'id', profile: Profile('Rina', 'd@x', null));

  test("the browser account Google's own button signed in becomes the page's session", () async {
    final auth = MockAuth();
    when(() => auth.signInWithGoogleIdentity(account)).thenAnswer((_) async => 'tok');
    final cubit = LoginCubit(auth);
    await cubit.signedInWith(account);
    expect(cubit.state.token, 'tok');
    expect(cubit.state.failed, isFalse);
    await cubit.close();
  });

  test('a second press while the first account is traded is the same sign-in', () async {
    final auth = MockAuth();
    var calls = 0;
    when(() => auth.signInWithGoogleIdentity(account)).thenAnswer((_) async {
      calls++;
      return 'tok';
    });
    final cubit = LoginCubit(auth);
    await Future.wait([cubit.signedInWith(account), cubit.signedInWith(account)]);
    expect(calls, 1);
    await cubit.close();
  });

  test('the consent screen comes before the app opens, and its failure still signs in', () async {
    final auth = MockAuth();
    when(auth.signInWithGoogle).thenAnswer((_) async => 'tok');
    late LoginCubit cubit;
    String? during = 'unset';
    cubit = LoginCubit(
      auth,
      askConsent: () async {
        during = cubit.state.token;
        throw StateError('network');
      },
    );
    await cubit.signIn();
    expect(during, isNull);
    expect(cubit.state.token, 'tok');
    expect(cubit.state.failed, isFalse);
    await cubit.close();
  });

  test("closing Google's chooser brings the button back, not 'Signing in' forever", () async {
    final auth = MockAuth();
    when(auth.signInWithGoogle).thenThrow(const GoogleSignInException(code: GoogleSignInExceptionCode.canceled));
    final cubit = LoginCubit(auth);
    await cubit.signIn();
    expect(cubit.state.busy, isFalse);
    expect(cubit.state.failed, isFalse);
    await cubit.close();
  });
}
