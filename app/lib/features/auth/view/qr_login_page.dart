// Signing a computer in with the phone: the computer shows a QR, the signed-in phone scans it (scan_login_page.dart).
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:tabler_icons_plus/tabler_icons_plus.dart';

import '../../../core/widgets/secure_screen.dart';
import '../../../l10n/errors.dart';
import '../../../l10n/l10n.dart';
import '../bloc/qr_login_cubit.dart';
import '../data/auth_repository.dart';
import 'package:sora/core/widgets/edge_fade.dart';

/// The computer's QR page: closes with the session token once the phone has approved the code.
class QrLoginPage extends StatelessWidget {
  const QrLoginPage({super.key});

  @override
  Widget build(BuildContext context) =>
      BlocProvider(create: (ctx) => QrLoginCubit(ctx.read<AuthRepository>())..start(), child: const _QrView());
}

class _QrView extends StatelessWidget {
  const _QrView();

  @override
  Widget build(BuildContext context) => BlocConsumer<QrLoginCubit, QrLoginState>(
    listenWhen: (a, b) => b.token != null && a.token == null,
    listener: (context, s) => context.pop(s.token),
    builder: (context, s) => _page(context, s),
  );

  Widget _page(BuildContext context, QrLoginState s) {
    final t = Theme.of(context).textTheme;
    final c = Theme.of(context).colorScheme;
    final code = s.code;
    final signingIn = s.token != null;
    return SecureScreen(
      child: Scaffold(
        appBar: FadeAppBar(
          leading: IconButton(icon: const Icon(TablerIcons.arrowLeft), onPressed: () => context.pop()),
        ),
        body: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(32, 0, 32, 32),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 400),
                child: Column(
                  children: [
                    Text(context.l10n.authQrTitle, style: t.headlineSmall),
                    const SizedBox(height: 32),
                    SizedBox.square(
                      dimension: 240,
                      child: code != null && !signingIn
                          // white all around: the quiet zone the scanner needs, in the dark theme too
                          ? Container(
                              color: Colors.white,
                              padding: const EdgeInsets.all(16),
                              child: QrImageView(
                                data: '$loginQrPrefix$code',
                                backgroundColor: Colors.white,
                                padding: EdgeInsets.zero,
                              ),
                            )
                          : Center(
                              child: Text(
                                signingIn ? context.l10n.authSignInBusy : context.l10n.authQrMakingCode,
                                style: t.bodyLarge,
                              ),
                            ),
                    ),
                    const SizedBox(height: 32),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: Text(context.l10n.authQrSteps, style: t.bodyLarge?.copyWith(height: 1.6)),
                    ),
                    const SizedBox(height: 24),
                    Text(context.l10n.authQrCodeRefresh, style: t.bodySmall),
                    if (s.failed)
                      Padding(
                        padding: const EdgeInsets.only(top: 12),
                        child: Text(
                          s.failure == null ? context.l10n.authQrFailed : userError(context.l10n, s.failure!),
                          textAlign: TextAlign.center,
                          style: t.bodySmall?.copyWith(color: c.error),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
