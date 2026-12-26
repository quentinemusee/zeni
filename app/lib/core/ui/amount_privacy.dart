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
  static const _key = 'amounts_hidden';

  @override
  bool build() {
    unawaited(_restore());
    return false;
  }

  Future<void> _restore() async {
    if (await ref.read(localFlagsProvider).read(_key)) state = true;
  }

  /// Hides the amounts, or shows them again.
  void toggle() {
    state = !state;
    unawaited(ref.read(localFlagsProvider).write(_key, value: state));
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

  /// [amount] without cents, for labels that only give an order of
  /// magnitude.
  String roundMoney(Money amount) => AmountPrivacy.of(this)
      ? l10n.amountHidden
      : l10n.formatRoundMoney(amount);
}
