import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zeni/app/router/routes.dart';
import 'package:zeni/core/l10n/l10n.dart';
import 'package:zeni/core/ui/amount_privacy.dart';
import 'package:zeni/core/ui/zeni_colors.dart';
import 'package:zeni/features/late_changes/domain/entities/waiting_change.dart';
import 'package:zeni/features/late_changes/domain/usecases/group_returned.dart';
import 'package:zeni/features/late_changes/presentation/late_changes.dart';
import 'package:zeni/features/late_changes/presentation/waiting_sheet.dart';
import 'package:zeni/features/notifications/presentation/notifications_providers.dart';
import 'package:zeni/features/transactions/domain/entities/account_transaction.dart';
import 'package:zeni/features/transactions/presentation/category_labels.dart';
import 'package:zeni/features/transactions/presentation/change_category.dart';
import 'package:zeni/features/transactions/presentation/transaction_sheet.dart';
import 'package:zeni/features/transactions/presentation/transactions_providers.dart';

/// A change made without a connection that the server did not take: what
/// happened, and the button that settles it. It stays until the user
/// answers.
class ReturnedTile extends ConsumerWidget {
  /// Creates the tile of [card].
  const new(this.card, {super.key});

  /// What came back.
  final ReturnedCard card;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final changes = ref.read(lateChangesProvider.notifier);
    final returned = card.first;
    final ids = [for (final change in card.changes) change.id];
    void dismiss() => unawaited(changes.dismiss(ids));
    _Action leave(String label) => _Action(label, dismiss);
    final gotIt = leave(l10n.returnedGotIt);
    final again = [
      leave(l10n.returnedLeave),
      _Action(
        l10n.returnedRetry,
        () => unawaited(changes.retry(returned)),
        isMain: true,
      ),
    ];

    AccountTransaction? transaction(String id) =>
        (ref.watch(everyTransactionProvider).value ?? const [])
            .where((transaction) => transaction.id == id)
            .firstOrNull;

    _Action see(String transactionId) => _Action(l10n.returnedSee, () {
      dismiss();
      unawaited(showTransactionSheet(context, ref, transactionId));
    }, isMain: true);

    switch ((card.word, returned.change)) {
      case (.goneTransaction, PartsChange()):
        return _Card(
          text: l10n.returnedGone(card.changes.length),
          actions: [
            _Action(l10n.returnedSortAction, () {
              dismiss();
              unawaited(
                openForm(context, const QuickSortRoute(), keeps: 'sort'),
              );
            }, isMain: true),
          ],
        );

      case (.kept, final SortChange change):
        final now = transaction(change.transactionId);
        final category = ref.watch(categoriesByIdProvider)[now?.categoryId];
        final theirs = category == null
            ? l10n.transactionSplitBadge
            : categoryName(l10n, category);
        return _Card(
          text: l10n.returnedSorted(change.label, theirs),
          actions: [
            leave(l10n.returnedKeep(theirs)),
            _Action(
              l10n.returnedPutBack(change.categoryName),
              () => unawaited(changes.putBack(returned)),
              isMain: true,
            ),
          ],
        );

      case (.kept, final SplitChange change):
        return _Card(
          text: l10n.returnedSplit(change.label),
          actions: [
            leave(l10n.returnedLeave),
            _Action(
              l10n.returnedRetry,
              () => unawaited(changes.putBack(returned)),
              isMain: true,
            ),
          ],
        );

      case (.kept, final BalanceChange change):
        final account = ref.watch(accountsByIdProvider)[change.accountId];
        final theirs = account == null ? '' : context.money(account.balance);
        final mine = context.money(change.balance);
        return _Card(
          text: l10n.returnedBalance(change.name, theirs, mine),
          actions: [
            leave(l10n.returnedKeep(theirs)),
            _Action(
              l10n.returnedSet(mine),
              () => unawaited(changes.putBack(returned)),
              isMain: true,
            ),
          ],
        );

      case (.goneCategory, final SortChange change):
        final now = transaction(change.transactionId);
        return _Card(
          text: l10n.returnedCategoryGone(change.categoryName, change.label),
          actions: [
            if (now == null)
              gotIt
            else
              _Action(l10n.returnedChoose, () async {
                // The card stays until another category is chosen.
                if (await changeCategory(context, ref, now)) dismiss();
              }, isMain: true),
          ],
        );

      case (.failed, final PartsChange change):
        return _Card(text: l10n.returnedFailed(change.label), actions: again);

      case (.failed, final BalanceChange change):
        return _Card(text: l10n.returnedFailed(change.name), actions: again);

      case (_, final PartsChange change):
        final now = transaction(change.transactionId);
        return _Card(
          text: l10n.returnedFailed(change.label),
          actions: [if (now == null) gotIt else see(now.id)],
        );

      case (_, final BalanceChange change):
        return _Card(
          text: l10n.returnedAccountGone(change.name),
          actions: [gotIt],
        );

      case (.kept, final ShareChange change):
        return _Card(
          text: l10n.returnedShared(change.label),
          actions: [
            leave(l10n.returnedLeave),
            _Action(
              l10n.returnedRetry,
              () => unawaited(changes.putBack(returned)),
              isMain: true,
            ),
          ],
        );

      case (.goneTransaction, final ShareChange change):
        return _Card(
          text: l10n.returnedShareGone(change.label),
          actions: [gotIt],
        );

      case (.failed, final ShareChange change):
        return _Card(text: l10n.returnedFailed(change.label), actions: again);

      case (final word, final ShareChange change):
        final now = transaction(change.transactionId);
        return _Card(
          text: _groupText(l10n, word, change.label, change.spaceName),
          actions: [if (now == null) gotIt else see(now.id)],
        );

      case (.kept, final SettleChange change):
        return _Card(
          text: l10n.returnedSettled(settleText(context, ref, change)),
          actions: [
            leave(l10n.returnedLeave),
            _Action(
              l10n.returnedSettleAnyway,
              () => unawaited(changes.putBack(returned)),
              isMain: true,
            ),
          ],
        );

      case (.failed, final SettleChange change):
        return _Card(
          text: l10n.returnedFailed(settleText(context, ref, change)),
          actions: again,
        );

      case (final word, final SettleChange change):
        return _Card(
          text: _groupText(
            l10n,
            word,
            settleText(context, ref, change),
            change.spaceName,
          ),
          actions: [gotIt],
        );

      case (_, ReadChange() || LostChanges()):
        return _Card(text: l10n.returnedLost, actions: [gotIt]);
    }
  }
}

/// Why the group [space] did not get [what].
String _groupText(
  AppLocalizations l10n,
  ChangeWord word,
  String what,
  String space,
) => switch (word) {
  .goneSpace => l10n.returnedSpaceGone(what, space),
  .goneMember => l10n.returnedMemberGone(what, space),
  _ => l10n.returnedFailed(what),
};

class _Action {
  const new(this.label, this.run, {this.isMain = false});

  final String label;
  final VoidCallback run;

  /// Whether it is the one that settles what came back.
  final bool isMain;
}

class _Card extends StatelessWidget {
  const new({required this.text, required this.actions});

  final String text;
  final List<_Action> actions;

  @override
  Widget build(BuildContext context) => ListTile(
    leading: Icon(Icons.sync_problem, color: context.zeniColors.amber),
    title: Text(text),
    // Under the text: two of them never fit beside it.
    subtitle: Align(
      alignment: AlignmentDirectional.centerEnd,
      child: Wrap(
        alignment: WrapAlignment.end,
        spacing: 8,
        children: [
          for (final action in actions)
            if (action.isMain)
              FilledButton.tonal(
                onPressed: action.run,
                child: Text(action.label),
              )
            else
              TextButton(onPressed: action.run, child: Text(action.label)),
        ],
      ),
    ),
  );
}
