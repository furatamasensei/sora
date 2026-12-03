import 'package:flutter/services.dart' show HapticFeedback;
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:network_info_plus/network_info_plus.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../../core/analytics.dart';
import '../../../core/config.dart';
import '../../../core/widgets/dialogs.dart';
import '../../../core/widgets/secure_screen.dart';
import '../../../l10n/errors.dart';
import '../../../l10n/l10n.dart';
import '../../assistant/bloc/engine_cubit.dart';
import '../bloc/pairing_cubit.dart';
import '../data/glasses_repository.dart';
import '../data/pair_feed.dart';
import 'widgets/camera_view.dart';

/// WiFi name and password → a one-time code → the QR, with the glasses' camera view under it. Closes once the server
/// lists glasses paired after the code was made.
class PairingPage extends StatelessWidget {
  const PairingPage({super.key});

  @override
  Widget build(BuildContext context) => BlocProvider(
    create: (ctx) => PairingCubit(ctx.read<GlassesRepository>(), analytics: ctx.read<Analytics>()),
    child: _PairingView(feed: context.read<EngineCubit>().engine.pairFeed),
  );
}

class _PairingView extends StatefulWidget {
  const _PairingView({required this.feed});
  final PairFeed? feed;

  @override
  State<_PairingView> createState() => _PairingViewState();
}

class _PairingViewState extends State<_PairingView> {
  final _ssid = TextEditingController();
  final _pass = TextEditingController();

  @override
  void initState() {
    super.initState();
    widget.feed?.pairStatus.addListener(_buzz);
    widget.feed?.watching(true);
    // Android names the WiFi only with the location permission (onboarding asks for it), in quotes.
    NetworkInfo().getWifiName().then((n) {
      final s = n?.replaceAll('"', '');
      if (mounted && s != null && !s.startsWith('<') && _ssid.text.isEmpty) _ssid.text = s; // "<unknown ssid>"
    }, onError: (_) {});
  }

  /// Buzz when the glasses have read the QR ("wifi" is their first state after a scan) and when pairing succeeds.
  void _buzz() {
    final s = widget.feed?.pairStatus.value?.$1;
    if (s == 'wifi' || s == 'berhasil') HapticFeedback.heavyImpact(); // l10n-ignore: status word the glasses send, not shown
  }

  /// After a failed attempt: back to the form, the glasses keep scanning.
  void _reset(PairFeed f) {
    f.pairStatus.value = null;
    f.scan.value = null; // the frame from before the attempt is stale
    context.read<PairingCubit>().reset();
  }

  @override
  void dispose() {
    widget.feed?.pairStatus.removeListener(_buzz);
    widget.feed?.watching(false);
    _ssid.dispose();
    _pass.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => BlocConsumer<PairingCubit, PairingState>(
    listenWhen: (a, b) => !a.paired && b.paired,
    listener: (context, _) {
      toast(context, context.l10n.glassesPairedToast);
      context.pop(true);
    },
    builder: (context, s) {
      final t = Theme.of(context).textTheme;
      final c = Theme.of(context).colorScheme;
      final form = <Widget>[
        if (s.payload == null) ...[
          TextField(
            controller: _ssid,
            decoration: InputDecoration(labelText: context.l10n.glassesWifiName),
          ),
          TextField(
            controller: _pass,
            obscureText: true,
            decoration: InputDecoration(labelText: context.l10n.glassesWifiPassword),
          ),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: s.busy ? null : () => context.read<PairingCubit>().makeCode(_ssid.text, _pass.text),
            child: Text(s.busy ? context.l10n.glassesMaking : context.l10n.glassesMakeQr),
          ),
          const SizedBox(height: 16),
        ],
      ];
      final qr = Expanded(
        child: LayoutBuilder(
          builder: (_, box) => Center(
            child: SizedBox.square(
              dimension: box.maxWidth < box.maxHeight ? box.maxWidth : box.maxHeight,
              child: s.payload != null
                  // white all around: the quiet zone the scanner needs, in the dark theme too
                  ? Container(
                      color: Colors.white,
                      padding: const EdgeInsets.all(16),
                      child: QrImageView(data: s.payload!, backgroundColor: Colors.white, padding: EdgeInsets.zero),
                    )
                  : Container(
                      alignment: Alignment.center,
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: c.surfaceContainerHighest,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        s.failure != null
                            ? userError(context.l10n, s.failure!)
                            : s.expired
                            ? context.l10n.glassesCodeExpired
                            : context.l10n.glassesQrHere,
                        textAlign: TextAlign.center,
                        style: t.bodyMedium?.copyWith(color: s.failure != null || s.expired ? c.error : null),
                      ),
                    ),
            ),
          ),
        ),
      );
      // `wide`: the layout's own width decides, not the window's (the padding takes 48 px of it)
      List<Widget> view(bool wide) => [
        if (s.payload != null) ...[
          const SizedBox(height: 8),
          Text(context.l10n.glassesAimAtQr, style: t.bodyLarge, textAlign: TextAlign.center),
        ],
        const SizedBox(height: 16),
        Text(context.l10n.glassesCameraTitle, style: t.titleSmall),
        const SizedBox(height: 8),
        // bigger beside the QR on a wide screen, where there is room
        SizedBox(height: wide ? 320 : 140, child: CameraView(widget.feed)),
        if (widget.feed case final f?)
          ValueListenableBuilder(
            valueListenable: f.pairStatus,
            builder: (_, p, _) {
              if (p == null) return const SizedBox.shrink();
              final failed = const {'wifi_gagal', 'ditolak', 'gagal'}.contains(p.$1); // l10n-ignore: status word the glasses send, not shown
              return Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Column(
                  children: [
                    Text(
                      p.$2,
                      textAlign: TextAlign.center,
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: t.bodySmall?.copyWith(color: failed ? c.error : null),
                    ),
                    if (failed) TextButton(onPressed: () => _reset(f), child: Text(context.l10n.glassesTryAgain)),
                  ],
                ),
              );
            },
          ),
      ];
      // One screen, no scrolling: the QR and what the glasses see stay in view together while aiming. Wide (a
      // computer): side by side; narrow (a phone): the camera view under the QR.
      return SecureScreen(
        child: Scaffold(
          appBar: AppBar(title: Text(context.l10n.glassesPairTitle)),
          body: Padding(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
            child: LayoutBuilder(
              builder: (context, box) => box.maxWidth >= wideLayout
                  ? Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      spacing: 32,
                      children: [
                        Expanded(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [...form, qr]),
                        ),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: view(true),
                          ),
                        ),
                      ],
                    )
                  : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [...form, qr, ...view(false)]),
            ),
        ),
        ),
      );
    },
  );
}
