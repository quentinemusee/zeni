import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:zeni/features/budgets/domain/entities/budget_month.dart';
import 'package:zeni/features/budgets/presentation/budgets_providers.dart';
import 'package:zeni/features/spaces/presentation/spaces_providers.dart';
import 'package:zeni/features/transactions/domain/entities/account_transaction.dart';
import 'package:zeni/features/transactions/domain/entities/label_group.dart';
import 'package:zeni/features/transactions/domain/usecases/suggest_categories.dart';
import 'package:zeni/features/transactions/presentation/transactions_controller.dart';
import 'package:zeni/features/transactions/presentation/transactions_providers.dart';

part 'quick_sort_controller.g.dart';

/// The category chosen for a card.
typedef SortDecision = ({LabelGroup group, String categoryId});

/// Where the quick sort stands.
@immutable
final class QuickSortState {
  /// Creates a state.
  const new({
    this.ready = true,
    this.cards = const [],
    this.total = 0,
    this.sorted = 0,
    this.later = 0,
    this.last,
  });

  /// Whether the cards are dealt.
  final bool ready;

  /// The cards left, the one shown first.
  final List<LabelGroup> cards;

  /// How many transactions there were to sort.
  final int total;

  /// How many are sorted.
  final int sorted;

  /// How many were left for later.
  final int later;

  /// The last decision, while it can be undone.
  final SortDecision? last;

  /// The card shown, `null` at the end.
  LabelGroup? get card => cards.firstOrNull;

  /// How many transactions are behind the user.
  int get done => sorted + later;

  QuickSortState _with({
    List<LabelGroup>? cards,
    int? sorted,
    int? later,
    SortDecision? last,
  }) => QuickSortState(
    cards: cards ?? this.cards,
    total: total,
    sorted: sorted ?? this.sorted,
    later: later ?? this.later,
    last: last,
  );
}

/// Deals the transactions to sort as cards, one for all those that read
/// alike; with a month, only what this month has. A decision is only sent a
/// moment later, so that undoing it leaves no trace.
@riverpod
class QuickSort extends _$QuickSort {
  /// How long a decision can be undone.
  static const patience = Duration(seconds: 4);

  Timer? _timer;
  late SuggestCategories _suggest;

  @override
  QuickSortState build({BudgetMonth? month}) {
    final current = ref.watch(currentBudgetMonthProvider);
    final ready =
        current != null &&
        ref.watch(transactionsProvider.select((value) => value.hasValue)) &&
        ref.watch(categoriesProvider.select((value) => value.hasValue));
    if (!ready) return const QuickSortState(ready: false);

    // The cards are dealt once: what is sorted must not shuffle them, nor
    // the suggestions under the finger.
    final startDay =
        ref.read(currentSpaceProvider).value?.budgetMonthStartDay ?? 1;
    BudgetMonth monthOf(AccountTransaction transaction) =>
        BudgetMonth.containing(transaction.bookedAt, startDay: startDay);
    _suggest = SuggestCategories(
      history: ref.read(transactionsProvider).value ?? const [],
      categories: ref.read(categoriesProvider).value ?? const [],
    );
    final groups = [
      for (final group in LabelGroup.of(ref.read(transactionsToSortProvider)))
        if (month == null || group.transactions.any((t) => monthOf(t) == month))
          group,
    ];
    bool isRecent(LabelGroup group) =>
        monthOf(group.latest).compareTo(current) >= 0;

    final controller = ref.read(transactionsControllerProvider.notifier);
    // The system may close an app that is left, with what it still waits for.
    final lifecycle = AppLifecycleListener(onHide: _send);
    ref.onDispose(() {
      lifecycle.dispose();
      _timer?.cancel();
      // Leaving keeps the last decision. This object outlives a rebuild.
      if (_waiting case final decision?) {
        _waiting = null;
        scheduleMicrotask(() => unawaited(_save(controller, decision)));
      }
    });
    return QuickSortState(
      cards: [
        ...groups.where(isRecent),
        ...groups.where((group) => !isRecent(group)),
      ],
      total: groups.fold(0, (sum, group) => sum + group.count),
    );
  }

  /// The decision not sent yet.
  SortDecision? _waiting;

  /// The likeliest categories of [group].
  List<String> suggestionsFor(LabelGroup group) => _suggest(group);

  /// Puts [card], the one shown, in [categoryId].
  void sort(LabelGroup card, String categoryId) {
    // The second of two taps may come before the next card shows.
    if (card != state.card) return;
    _send();
    final decision = (group: card, categoryId: categoryId);
    _waiting = decision;
    _timer = Timer(patience, _send);
    state = state._with(
      cards: _after(card),
      sorted: state.sorted + card.count,
      last: decision,
    );
  }

  /// Leaves [card], the one shown, for another time.
  void later(LabelGroup card) {
    if (card != state.card) return;
    state = state._with(
      cards: _after(card),
      later: state.later + card.count,
      last: state.last,
    );
  }

  /// Takes the last decision back: its card returns.
  void undo() {
    final decision = _waiting;
    if (decision == null) return;
    _timer?.cancel();
    _waiting = null;
    state = state._with(
      cards: [decision.group, ...state.cards],
      sorted: state.sorted - decision.group.count,
    );
  }

  /// The cards after [card] that still need a decision: sorting one may have
  /// sorted another that reads the same.
  List<LabelGroup> _after(LabelGroup card) {
    final left = {
      for (final transaction in ref.read(transactionsToSortProvider))
        transaction.id,
    };
    return [
      for (final group in state.cards.skip(1))
        if (group.transactions.any((t) => left.contains(t.id))) group,
    ];
  }

  void _send() {
    _timer?.cancel();
    final decision = _waiting;
    if (decision == null) return;
    _waiting = null;
    state = state._with();
    unawaited(
      _save(ref.read(transactionsControllerProvider.notifier), decision).then((
        saved,
      ) {
        // The failure shows by itself; the card comes back at the end.
        if (saved || !ref.mounted) return;
        state = state._with(
          cards: [...state.cards, decision.group],
          sorted: state.sorted - decision.group.count,
          last: state.last,
        );
      }),
    );
  }

  /// Tells whether the decision is saved, or kept until the server can be
  /// reached.
  static Future<bool> _save(
    TransactionsController controller,
    SortDecision decision,
  ) async =>
      await controller.setCategory(
        decision.group.latest,
        decision.categoryId,
        applyToPast: decision.group.count > 1,
      ) !=
      null;
}
