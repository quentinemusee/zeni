import 'package:meta/meta.dart';
import 'package:zeni/core/money/money.dart';
import 'package:zeni/features/accounts/domain/entities/account_kind.dart';

/// A bank account, synced from a bank connection or kept by hand.
@immutable
final class Account {
  /// Creates an account.
  const new({
    required this.id,
    required this.spaceId,
    required this.kind,
    required this.name,
    required this.balance,
    this.connectionId,
    this.institutionName,
    this.ibanMasked,
    this.balanceAt,
    this.expectedBalance,
    this.isCard = false,
  });

  /// The account id.
  final String id;

  /// The space the account belongs to.
  final String spaceId;

  /// The bank connection it is synced from; `null` for a manual account.
  final String? connectionId;

  /// Checking, savings or investment.
  final AccountKind kind;

  /// The account name.
  final String name;

  /// The bank or institution, when known.
  final String? institutionName;

  /// The IBAN with its middle digits hidden, when the bank gives one.
  final String? ibanMasked;

  /// The end of the IBAN, enough to tell accounts apart in a list.
  String? get ibanEnd => ibanMasked == null || ibanMasked!.length <= 4
      ? ibanMasked
      : '•••• ${ibanMasked!.substring(ibanMasked!.length - 4)}';

  /// The current balance.
  final Money balance;

  /// The expected balance the bank gives besides [balance] (booked plus the
  /// day's and not yet booked operations); `null` when it gives none.
  final Money? expectedBalance;

  /// When the balance was last known: last sync, or last manual update.
  final DateTime? balanceAt;

  /// Whether it is a payment card some banks expose as an account: kept for
  /// its transactions, never listed with the accounts.
  final bool isCard;

  /// The name to give next to an operation: a payment card goes by its bank,
  /// which does not say the account it debits.
  String get shownName => isCard ? institutionName ?? name : name;

  /// Whether the balance is typed by hand.
  bool get isManual => connectionId == null;

  @override
  bool operator ==(Object other) =>
      other is Account &&
      other.id == id &&
      other.spaceId == spaceId &&
      other.connectionId == connectionId &&
      other.kind == kind &&
      other.name == name &&
      other.institutionName == institutionName &&
      other.ibanMasked == ibanMasked &&
      other.balance == balance &&
      other.balanceAt == balanceAt &&
      other.expectedBalance == expectedBalance &&
      other.isCard == isCard;

  @override
  int get hashCode => Object.hash(
    id,
    spaceId,
    connectionId,
    kind,
    name,
    institutionName,
    ibanMasked,
    balance,
    balanceAt,
    expectedBalance,
    isCard,
  );

  @override
  String toString() => 'Account($id, $name, $kind, $balance)';
}
