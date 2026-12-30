import 'package:freezed_annotation/freezed_annotation.dart';

part 'shared_expenses_dtos.freezed.dart';
part 'shared_expenses_dtos.g.dart';

Object? _currency(Map<dynamic, dynamic> json, String key) =>
    (json['transactions'] as Map<String, Object?>?)?['currency'];

/// A `public.shared_expenses` row with its shares and the currency of its
/// transaction.
@freezed
abstract class SharedExpenseDto with _$SharedExpenseDto {
  const factory({
    required String transactionId,
    required String spaceId,
    required int amountCents,
    required String payerId,
    required bool balanced,
    @JsonKey(readValue: _currency) required String currency,
    @JsonKey(name: 'shared_expense_shares')
    @Default(<ExpenseShareDto>[])
    List<ExpenseShareDto> shares,
  }) = _SharedExpenseDto;

  factory fromJson(Map<String, Object?> json) =>
      _$SharedExpenseDtoFromJson(json);

  /// The columns to select.
  static const columns =
      'transaction_id, space_id, amount_cents, payer_id, balanced, '
      'transactions(currency), shared_expense_shares(user_id, amount_cents)';
}

/// A `public.shared_expense_shares` row.
@freezed
abstract class ExpenseShareDto with _$ExpenseShareDto {
  const factory({required String userId, required int amountCents}) =
      _ExpenseShareDto;

  factory fromJson(Map<String, Object?> json) =>
      _$ExpenseShareDtoFromJson(json);
}

/// A `public.settlements` row.
@freezed
abstract class SettlementDto with _$SettlementDto {
  const factory({
    required String id,
    required String spaceId,
    required String fromUser,
    required String toUser,
    required int amountCents,
    required String currency,
    required DateTime createdAt,
    String? transactionId,
  }) = _SettlementDto;

  factory fromJson(Map<String, Object?> json) => _$SettlementDtoFromJson(json);

  /// The columns to select.
  static const columns =
      'id, space_id, from_user, to_user, amount_cents, currency, '
      'transaction_id, created_at';
}

/// A `public.space_balance` row.
@freezed
abstract class MemberBalanceDto with _$MemberBalanceDto {
  const factory({
    required String currency,
    required String userId,
    required int netCents,
  }) = _MemberBalanceDto;

  factory fromJson(Map<String, Object?> json) =>
      _$MemberBalanceDtoFromJson(json);
}

/// A `public.settle_plan_payments` row.
@freezed
abstract class DebtPaymentDto with _$DebtPaymentDto {
  const factory({
    required String currency,
    required String fromUser,
    required String toUser,
    required DateTime bookedOn,
  }) = _DebtPaymentDto;

  factory fromJson(Map<String, Object?> json) => _$DebtPaymentDtoFromJson(json);
}

/// A `public.space_settle_plan` row.
@freezed
abstract class SettleTransferDto with _$SettleTransferDto {
  const factory({
    required String currency,
    required String fromUser,
    required String toUser,
    required int amountCents,
  }) = _SettleTransferDto;

  factory fromJson(Map<String, Object?> json) =>
      _$SettleTransferDtoFromJson(json);
}
