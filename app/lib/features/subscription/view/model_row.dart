import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tabler_icons_plus/tabler_icons_plus.dart';

import '../../../core/layout/adaptive_sheet.dart';
import '../../../core/model_choice.dart';
import '../../../l10n/l10n.dart';
import '../data/subscription_repository.dart';

/// The model a Max or Ultra plan may pick; the default model for everyone else, so the row hides itself.
class ModelRow extends StatelessWidget {
  const ModelRow({super.key});

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<Quota?>(
    valueListenable: context.read<SubscriptionRepository>().last,
    builder: (context, q, _) {
      if (q == null || !q.picksModel || q.models.length < 2) return const SizedBox.shrink();
      return ValueListenableBuilder<String>(
        valueListenable: modelChoice,
        builder: (context, chosen, _) => ListTile(
          leading: const Icon(TablerIcons.cpu),
          title: Text(context.l10n.planModel),
          subtitle: Text('$chosen · ${context.l10n.planModelApplies}'),
          trailing: const Icon(TablerIcons.chevronRight),
          onTap: () => showAdaptiveSheet<void>(
            context,
            builder: (sheet) => SafeArea(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
                    child: Text(sheet.l10n.planModel, style: Theme.of(sheet).textTheme.titleMedium),
                  ),
                  for (final m in q.models)
                    ListTile(
                      contentPadding: const EdgeInsets.symmetric(horizontal: 24),
                      title: Text(m),
                      trailing: m == chosen ? Icon(TablerIcons.check, color: Theme.of(sheet).colorScheme.primary) : null,
                      selected: m == chosen,
                      onTap: () {
                        unawaited(setModelChoice(m));
                        Navigator.of(sheet).pop();
                      },
                    ),
                  const SizedBox(height: 8),
                ],
              ),
            ),
          ),
        ),
      );
    },
  );
}
