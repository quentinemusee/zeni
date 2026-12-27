import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zeni/app/router/routes.dart';
import 'package:zeni/core/l10n/l10n.dart';
import 'package:zeni/features/contributions/presentation/contribution_texts.dart';
import 'package:zeni/features/contributions/presentation/contributions_providers.dart';
import 'package:zeni/features/spaces/presentation/spaces_providers.dart';

/// Where the contributions of the group shown stand, and the way to them;
/// nothing when there is nothing to say.
class ContributionsCard extends ConsumerWidget {
  /// Creates the card.
  const new({this.margin, super.key});

  /// The space around the card.
  final EdgeInsetsGeometry? margin;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final contributions = ref.watch(shownContributionsProvider);
    final space = ref.watch(currentSpaceProvider).value;
    if (contributions == null || space == null) return const SizedBox.shrink();
    return Card(
      margin: margin,
      child: ListTile(
        leading: const Icon(contributionIcon),
        title: Text(context.l10n.contributionsTitle),
        subtitle: Text(
          contributionsSummary(context, ref, contributions, space.id),
        ),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => unawaited(const ContributionsRoute().push<void>(context)),
      ),
    );
  }
}
