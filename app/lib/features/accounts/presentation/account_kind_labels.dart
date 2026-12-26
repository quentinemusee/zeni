import 'package:material_ui/material_ui.dart';
import 'package:zeni/core/l10n/l10n.dart';
import 'package:zeni/core/ui/zeni_colors.dart';
import 'package:zeni/features/accounts/domain/entities/account_kind.dart';

/// Labels and icons of the account kinds.
extension AccountKindLabels on AccountKind {
  /// The group title, plural.
  String groupLabel(AppLocalizations l10n) => switch (this) {
    AccountKind.checking => l10n.accountKindChecking,
    AccountKind.savings => l10n.accountKindSavings,
    AccountKind.investment => l10n.accountKindInvestment,
  };

  /// The label of one account of this kind.
  String label(AppLocalizations l10n) => switch (this) {
    AccountKind.checking => l10n.accountKindCheckingOne,
    AccountKind.savings => l10n.accountKindSavingsOne,
    AccountKind.investment => l10n.accountKindInvestmentOne,
  };

  /// The color that tells this kind apart in the net worth.
  Color color(ZeniColors colors) => switch (this) {
    AccountKind.checking => colors.jade,
    AccountKind.savings => colors.indigo,
    AccountKind.investment => colors.amber,
  };

  /// The icon of this kind.
  IconData get icon => switch (this) {
    AccountKind.checking => Icons.account_balance_wallet_outlined,
    AccountKind.savings => Icons.savings_outlined,
    AccountKind.investment => Icons.trending_up,
  };
}
