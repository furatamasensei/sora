import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../bloc/scan_login_cubit.dart';
import '../data/auth_repository.dart';

/// The phone's side of signing a computer in: scan its QR.
class ScanLoginPage extends StatelessWidget {
  const ScanLoginPage({super.key});

  @override
  Widget build(BuildContext context) => BlocProvider(create: (ctx) => ScanLoginCubit(ctx.read<AuthRepository>()), child: const _ScanView());
}

class _ScanView extends StatefulWidget {
  const _ScanView();

  @override
  State<_ScanView> createState() => _ScanViewState();
}

class _ScanViewState extends State<_ScanView> {
  final _scanner = MobileScannerController();

  @override
  void dispose() {
    _scanner.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => BlocConsumer<ScanLoginCubit, (ScanStep, String)>(
    listenWhen: (a, b) => b.$1 == ScanStep.linked && a.$1 != b.$1,
    listener: (context, _) async {
      await _scanner.stop();
      await Future<void>.delayed(const Duration(seconds: 1));
      if (context.mounted) context.pop();
    },
    builder: (context, s) => Scaffold(
      appBar: AppBar(title: const Text('Tautkan komputer')),
      body: Column(
        children: [
          Expanded(
            child: MobileScanner(
              controller: _scanner,
              onDetect: (c) => context.read<ScanLoginCubit>().scanned(c.barcodes.map((b) => b.rawValue ?? '')),
            ),
          ),
          Padding(padding: const EdgeInsets.all(24), child: Text(s.$2, textAlign: TextAlign.center, style: Theme.of(context).textTheme.bodyLarge)),
        ],
      ),
    ),
  );
}
