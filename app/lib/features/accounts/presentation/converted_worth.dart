import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:zeni/core/l10n/l10n.dart';
import 'package:zeni/core/storage/local_flags.dart';
import 'package:zeni/core/ui/amount_privacy.dart';
import 'package:zeni/features/accounts/domain/entities/net_worth.dart';

part 'converted_worth.g.dart';

/// Whether the net worth also gives its total in one currency; not until the
/// user asks for it.
@Riverpod(keepAlive: true)
class WorthConverted extends _$WorthConverted {
  /// The name of the choice among the local flags.
  static const flag = 'worth_converted';

  bool _chosen = false;

  @override
  bool build() {
    unawaited(_restore());
    return false;
  }

  Future<void> _restore() async {
    final converted = await ref.read(localFlagsProvider).read(flag);
    if (ref.mounted && !_chosen) state = converted;
  }

  /// Shows the converted total, or not any more.
  void choose({required bool converted}) {
    _chosen = true;
    state = converted;
    unawaited(ref.read(localFlagsProvider).write(flag, value: converted));
  }
}

/// Offers the total of every currency in the main one and, once asked for,
/// gives it with the day of its rates and what it leaves out.
class ConvertedWorthSection extends ConsumerWidget {
  /// Creates the section.
  const new(this.converted, {super.key});

  /// What the server converted.
  final ConvertedNetWorth converted;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final note = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final isShown = ref.watch(worthConvertedProvider);
    final leftOut = converted.leftOut.map((currency) => currency.code);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(l10n.convertedWorthTitle(converted.total.currency.code)),
          subtitle: isShown ? null : Text(l10n.convertedWorthHint),
          value: isShown,
          onChanged: (value) => ref
              .read(worthConvertedProvider.notifier)
              .choose(converted: value),
        ),
        if (isShown) ...[
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              l10n.convertedWorthTotal(context.money(converted.total)),
              style: theme.textTheme.headlineSmall?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          const SizedBox(height: 4),
          Text(
            l10n.convertedWorthRates(l10n.formatDate(converted.ratesOn)),
            style: note,
          ),
          if (leftOut.isNotEmpty)
            Text(l10n.convertedWorthLeftOut(leftOut.join(', ')), style: note),
        ],
      ],
    );
  }
}
