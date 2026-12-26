import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zeni/core/l10n/l10n.dart';
import 'package:zeni/features/home/presentation/home_providers.dart';
import 'package:zeni/features/sharing/presentation/space_switcher.dart';
import 'package:zeni/features/spaces/domain/entities/space.dart';
import 'package:zeni/features/spaces/presentation/spaces_providers.dart';

/// The spaces of the user, side by side: a tap shows another one. The last
/// chip adds a group.
class SpaceChips extends ConsumerWidget {
  /// Creates the chips.
  const new({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final current = ref.watch(currentSpaceProvider).value;
    final spaces = ref.watch(spacesProvider).value ?? const <Space>[];
    if (spaces.isEmpty) return const SizedBox.shrink();
    final alone = spaces.length < 2;
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Row(
        spacing: 8,
        children: [
          if (!alone)
            for (final space in spaces)
              _SpaceChip(space: space, selected: space.id == current?.id),
          ActionChip(
            avatar: alone ? const Icon(Icons.group_add_outlined) : null,
            tooltip: l10n.spaceAdd,
            label: alone
                ? Text(l10n.spaceAdd)
                : const Icon(Icons.add, size: 18),
            onPressed: () => unawaited(addSpace(context, ref)),
          ),
        ],
      ),
    );
  }
}

class _SpaceChip extends ConsumerWidget {
  const new({required this.space, required this.selected});

  final Space space;
  final bool selected;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    // What waits in the space shown is already on the screen.
    final waiting = !selected && ref.watch(spaceNeedsMeProvider(space.id));
    return Semantics(
      hint: waiting ? l10n.todoTitle : null,
      child: Badge(
        isLabelVisible: waiting,
        smallSize: 10,
        child: ChoiceChip(
          avatar: Icon(
            space.isPersonal ? Icons.person_outline : Icons.group_outlined,
          ),
          showCheckmark: false,
          label: Text(spaceLabel(l10n, space)),
          selected: selected,
          onSelected: (_) =>
              ref.read(selectedSpaceIdProvider.notifier).select(space.id),
        ),
      ),
    );
  }
}
