import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tabler_icons_plus/tabler_icons_plus.dart';

import '../../../app/app_cubit.dart';
import '../../../l10n/errors.dart';
import '../../../l10n/l10n.dart';
import '../../../ui/voice/orb_size.dart';
import '../../../ui/voice/voice_ring.dart';
import '../bloc/login_cubit.dart';
import '../data/auth_repository.dart';

/// Sign-in page: the only way into the app.
class LoginPage extends StatelessWidget {
  const LoginPage({super.key});

  @override
  Widget build(BuildContext context) =>
      BlocProvider(create: (ctx) => LoginCubit(ctx.read<AuthRepository>()), child: const _LoginView());
}

class _LoginView extends StatelessWidget {
  const _LoginView();

  /// The computer's other way in: the signed-in phone scans a QR.
  Future<void> _qr(BuildContext context) async {
    final token = await context.push<String>('/login/qr');
    if (token != null && context.mounted) await context.read<AppCubit>().signedIn(token);
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return BlocConsumer<LoginCubit, LoginState>(
      listenWhen: (a, b) => b.token != null && a.token != b.token,
      listener: (context, s) => context.read<AppCubit>().signedIn(s.token!),
      builder: (context, s) {
        final cubit = context.read<LoginCubit>();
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
                            Text(context.l10n.authSignInSubtitle, style: t.bodyLarge, textAlign: TextAlign.center),
                            const Spacer(),
                            if (s.failed)
                              Padding(
                                padding: const EdgeInsets.only(bottom: 12),
                                child: Text(
                                  s.failure == null ? context.l10n.authSignInFailed : userError(context.l10n, s.failure!),
                                  textAlign: TextAlign.center,
                                  style: t.bodySmall?.copyWith(color: Theme.of(context).colorScheme.error),
                                ),
                              ),
                            SizedBox(
                              width: double.infinity,
                              child: FilledButton.icon(
                                onPressed: s.busy ? null : () => unawaited(cubit.signIn()),
                                icon: const Icon(TablerIcons.brandGoogle, size: 20),
                                label: Text(s.busy ? context.l10n.authSignInBusy : context.l10n.authSignInGoogle),
                              ),
                            ),
                            // a computer signs in in the browser: closing that tab must not leave this waiting
                            if (s.busy && cubit.cancellable)
                              TextButton(onPressed: cubit.cancel, child: Text(context.l10n.authCancel)),
                            if (!Platform.isAndroid) ...[
                              const SizedBox(height: 12),
                              SizedBox(
                                width: double.infinity,
                                child: OutlinedButton.icon(
                                  onPressed: s.busy ? null : () => _qr(context),
                                  icon: const Icon(TablerIcons.qrcode, size: 20),
                                  label: Text(context.l10n.authSignInQr),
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
      },
    );
  }
}
