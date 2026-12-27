import 'dart:async';
import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zeni/core/l10n/l10n.dart';
import 'package:zeni/core/ui/action_tile.dart';
import 'package:zeni/core/ui/amount_privacy.dart';
import 'package:zeni/core/ui/zeni_colors.dart';
import 'package:zeni/features/accounts/domain/entities/bank_connection.dart';
import 'package:zeni/features/accounts/presentation/accounts_providers.dart';
import 'package:zeni/features/budgets/presentation/month_recap.dart';
import 'package:zeni/features/contributions/presentation/contribution_texts.dart';
import 'package:zeni/features/notifications/domain/entities/app_notification.dart';
import 'package:zeni/features/notifications/presentation/open_notification.dart';
import 'package:zeni/features/sharing/domain/entities/space_request.dart';
import 'package:zeni/features/sharing/presentation/request_text.dart';
import 'package:zeni/features/sharing/presentation/sharing_providers.dart';
import 'package:zeni/features/spaces/presentation/spaces_providers.dart';
import 'package:zeni/features/transactions/domain/entities/readable_label.dart';
import 'package:zeni/features/transactions/presentation/category_labels.dart';
import 'package:zeni/features/transactions/presentation/transactions_providers.dart';

/// How an event shows: its picture, its title, then what there is to know.
typedef _Description = ({Widget mark, String title, List<String> details});

/// Something that happened, where and when; opens what it is about.
class NotificationTile extends ConsumerWidget {
  /// Creates the tile.
  const new({required this.notification, super.key});

  /// What happened.
  final AppNotification notification;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final (:mark, :title, :details) = switch (notification.event) {
      final BudgetReached event => _budget(context, ref, event),
      final BankExpiring event => _bank(context, ref, event),
      final SpaceChange event => _change(context, ref, event),
      LargeExpense(:final label, :final amount, :final bookedOn) => (
        mark: _Mark(
          icon: Icons.payments_outlined,
          color: context.zeniColors.amber,
        ),
        title: l10n.activityLargeExpense(context.money(-amount)),
        details: [readableLabel(label), l10n.formatShortDate(bookedOn)],
      ),
      NewSubscription(:final label, :final amount) => (
        mark: _Mark(icon: Icons.autorenew, color: context.zeniColors.jade),
        title: l10n.activitySubscription,
        details: [
          l10n.activityMonthly(readableLabel(label), context.money(-amount)),
        ],
      ),
      ContributionMissing(:final dueOn, :final expected, :final received) => (
        mark: _Mark(icon: contributionIcon, color: context.zeniColors.amber),
        title: l10n.contributionNotArrived,
        details: [
          contributionDueText(
            context,
            expected: expected,
            received: received,
            dueOn: dueOn,
          ),
        ],
      ),
      MonthEnded(:final month) => (
        mark: _Mark(icon: recapIcon, color: context.zeniColors.indigo),
        title: monthOverText(l10n, month),
        details: [l10n.monthOverHint],
      ),
    };
    final group = [...?ref.watch(spacesProvider).value]
        .where((space) => space.id == notification.spaceId && !space.isPersonal)
        .firstOrNull;
    return ActionTile(
      leading: mark,
      title: Text(title),
      subtitle: Text([?group?.name, ...details].join(' · ')),
      trailing: Text(
        l10n.formatSince(notification.createdAt, ref.watch(clockProvider)),
      ),
      onTap: () => unawaited(openNotification(context, ref, notification)),
    );
  }

  static _Description _budget(
    BuildContext context,
    WidgetRef ref,
    BudgetReached event,
  ) {
    final l10n = context.l10n;
    final colors = context.zeniColors;
    final category = ref.watch(categoriesByIdProvider)[event.categoryId];
    final name = event.categoryId == null
        ? l10n.budgetTotal
        : category == null
        ? l10n.budgetTitle
        : categoryName(l10n, category);
    final spent = context.money(event.spent);
    // Without anything to spend, no percentage means anything.
    final nothing = event.budgeted.isZero || event.budgeted.isNegative;
    return (
      mark: _BudgetMark(
        icon: category == null
            ? Icons.donut_large_outlined
            : categoryIcon(category),
        share: event.percent / 100,
        color: event.isOver ? colors.vermilion : colors.amber,
      ),
      title: nothing
          ? l10n.activityBudgetOver(name)
          : l10n.activityBudget(name, event.percent),
      details: [
        if (nothing)
          l10n.activityBudgetNothingLeft(spent)
        else
          l10n.activityBudgetSpent(spent, context.money(event.budgeted)),
      ],
    );
  }

  static _Description _bank(
    BuildContext context,
    WidgetRef ref,
    BankExpiring event,
  ) {
    final l10n = context.l10n;
    final colors = context.zeniColors;
    final now = ref.watch(clockProvider);
    final renewed = [...?ref.watch(bankConnectionsProvider).value].any(
      (connection) =>
          connection.id == event.connectionId &&
          connection.consentState(now) == ConsentState.valid,
    );
    final past = event.expiresAt.isBefore(now);
    return (
      mark: renewed
          ? _Mark(icon: Icons.link, color: colors.jade)
          : _Mark(
              icon: Icons.link_off,
              color: past ? colors.vermilion : colors.amber,
            ),
      title: l10n.activityBank(
        event.institutionName,
        past ? 'past' : 'other',
        // The day and the month stay together.
        l10n
            .formatShortDate(event.expiresAt.toLocal())
            .replaceAll(' ', '\u00A0'),
      ),
      details: [
        if (renewed) l10n.activityBankRenewed else l10n.activityBankHint,
      ],
    );
  }

  _Description _change(BuildContext context, WidgetRef ref, SpaceChange event) {
    final l10n = context.l10n;
    final author = event.authorName ?? l10n.requestFormerMember;
    final spaceId = notification.spaceId;
    final request = [
      if (spaceId != null) ...?ref.watch(spaceRequestsProvider(spaceId)).value,
    ].where((request) => request.id == event.requestId).firstOrNull;
    return (
      mark: _Mark(
        icon: event.isApplied
            ? Icons.published_with_changes
            : Icons.how_to_vote_outlined,
        color: context.zeniColors.indigo,
      ),
      title: event.isApplied
          ? l10n.activityApplied(author)
          : l10n.todoRequest(author),
      details: [
        if (request != null) ...[
          describeRequest(context, ref, request),
          // Someone answered since, or changed their mind.
          if (request.status !=
              (event.isApplied
                  ? SpaceRequestStatus.applied
                  : SpaceRequestStatus.pending))
            requestStatusLabel(l10n, request.status),
        ],
      ],
    );
  }
}

/// The picture of an event.
class _Mark extends StatelessWidget {
  const new({required this.icon, required this.color});

  final IconData icon;
  final Color color;

  @override
  Widget build(BuildContext context) => CircleAvatar(
    // Any darker, and the amber could not be told from it.
    backgroundColor: color.withValues(alpha: 0.1),
    foregroundColor: color,
    child: Icon(icon, size: 20),
  );
}

/// The picture of a budget: its category in a ring whose stroke, as
/// everywhere in Zeni, is what is spent.
class _BudgetMark extends StatelessWidget {
  const new({required this.icon, required this.share, required this.color});

  final IconData icon;
  final double share;
  final Color color;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: 40,
    child: CustomPaint(
      painter: _RingPainter(
        share: share,
        color: color,
        track: context.zeniColors.track,
      ),
      child: Icon(
        icon,
        size: 18,
        color: Theme.of(context).colorScheme.onSurfaceVariant,
      ),
    ),
  );
}

class _RingPainter extends CustomPainter {
  const new({required this.share, required this.color, required this.track});

  static const _width = 4.0;

  final double share;
  final Color color;
  final Color track;

  @override
  void paint(Canvas canvas, Size size) {
    final ring = (Offset.zero & size).deflate(_width / 2);
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = _width;
    canvas
      ..drawOval(ring, paint..color = track)
      ..drawArc(
        ring,
        -pi / 2,
        2 * pi * min(share, 1),
        false,
        paint..color = color,
      );
  }

  @override
  bool shouldRepaint(_RingPainter oldDelegate) =>
      share != oldDelegate.share ||
      color != oldDelegate.color ||
      track != oldDelegate.track;
}
