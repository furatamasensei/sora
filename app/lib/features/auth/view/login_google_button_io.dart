// The phone's account picker and the computer's browser sign-in, started by the app's own button.
import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tabler_icons_plus/tabler_icons_plus.dart';

import '../../../l10n/l10n.dart';
import '../bloc/login_cubit.dart';

class LoginGoogleButton extends StatelessWidget {
  const LoginGoogleButton({super.key});

  @override
  Widget build(BuildContext context) {
    final busy = context.select((LoginCubit c) => c.state.busy);
    return SizedBox(
      width: double.infinity,
      child: FilledButton.icon(
        onPressed: busy ? null : () => unawaited(context.read<LoginCubit>().signIn()),
        icon: const Icon(TablerIcons.brandGoogle, size: 20),
        label: Text(busy ? context.l10n.authSignInBusy : context.l10n.authSignInGoogle),
      ),
    );
  }
}
