import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:zeni/core/l10n/l10n.dart';
import 'package:zeni/core/money/money.dart';
import 'package:zeni/core/storage/local_flags.dart';

part 'amount_privacy.g.dart';

/// Whether the amounts are hidden, to open the app in public.
@Riverpod(keepAlive: true)
class AmountsHidden extends _$AmountsHidden {
  /// The name of the choice among the local flags.
  static const flag = 'amounts_hidden';

  late Future<void> _restored;

  @override
  bool build() {
    _restored = _restore();
    return false;
  }

  /// Completes once the choice of the last launch is known.
  Future<void> whenRestored() => _restored;

  Future<void> _restore() async {
    if (await ref.read(localFlagsProvider).read(flag)) state = true;
  }

  /// Hides the amounts, or shows them again.
  void toggle() {
    state = !state;
    unawaited(ref.read(localFlagsProvider).write(flag, value: state));
  }
}

/// Tells the widgets below whether to hide the amounts; set once, above
/// every route.
class AmountPrivacy extends InheritedWidget {
  /// Creates the scope.
  const new({required this.hidden, required super.child, super.key});

  /// Whether the amounts are hidden.
  final bool hidden;

  /// Whether the amounts are hidden in [context].
  static bool of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AmountPrivacy>()?.hidden ??
      false;

  @override
  bool updateShouldNotify(AmountPrivacy oldWidget) =>
      oldWidget.hidden != hidden;
}

/// Amounts as text, respecting [AmountPrivacy].
extension MoneyContext on BuildContext {
  /// [amount] in the current locale, or dots when the amounts are hidden.
  ///
  /// With [signed], money coming in gets a plus sign.
  String money(Money amount, {bool signed = false}) {
    if (AmountPrivacy.of(this)) return l10n.amountHidden;
    final text = l10n.formatMoney(amount);
    return signed && amount.cents > 0 ? '+$text' : text;
  }

  /// [amount] to the cent, without its cents when there are none: for the
  /// figures of a summary, which must never differ from the operations.
  String shortMoney(Money amount) => AmountPrivacy.of(this)
      ? l10n.amountHidden
      : l10n.formatShortMoney(amount);

  /// [amount] without cents, only for what is an estimate and says so: an
  /// amount a day, an average.
  String roundMoney(Money amount) => AmountPrivacy.of(this)
      ? l10n.amountHidden
      : l10n.formatRoundMoney(amount);
}
