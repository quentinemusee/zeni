import 'package:freezed_annotation/freezed_annotation.dart';

part 'provisions_dtos.freezed.dart';
part 'provisions_dtos.g.dart';

/// A `public.provision_progress` row.
@freezed
abstract class ProvisionProgressDto with _$ProvisionProgressDto {
  const factory({
    required String provisionId,
    required String name,
    required String currency,
    required int amountCents,
    required List<DateTime> dueDates,
    required int shareCents,
    required int reservedCents,
    String? categoryId,
    String? signature,
    DateTime? nextDueOn,
    int? nextMonthsLeft,
    int? nextReservedCents,
    DateTime? lastDueOn,
    String? lastTransactionId,
    int? lastPaidCents,
    int? lastShortfallCents,
  }) = _ProvisionProgressDto;

  factory fromJson(Map<String, Object?> json) =>
      _$ProvisionProgressDtoFromJson(json);
}

/// A `public.recurring_series` row.
@freezed
abstract class RecurringSeriesDto with _$RecurringSeriesDto {
  const factory({
    required String signature,
    required String accountId,
    required String currency,
    required int amountCents,
    required DateTime lastBookedOn,
    required DateTime nextDueOn,
    required bool expected,
  }) = _RecurringSeriesDto;

  factory fromJson(Map<String, Object?> json) =>
      _$RecurringSeriesDtoFromJson(json);
}

/// A `public.ignored_series` row.
@freezed
abstract class IgnoredSeriesDto with _$IgnoredSeriesDto {
  const factory({
    required String signature,
    required int direction,
    required String currency,
    required DateTime createdAt,
  }) = _IgnoredSeriesDto;

  factory fromJson(Map<String, Object?> json) =>
      _$IgnoredSeriesDtoFromJson(json);

  /// The columns to select.
  static const columns = 'signature, direction, currency, created_at';
}

/// A `public.balance_header` row.
@freezed
abstract class BalanceHeaderDto with _$BalanceHeaderDto {
  const factory({
    required String currency,
    required int balanceCents,
    required int reservedCents,
    required int plannedOutCents,
    required int plannedInCents,
    required int availableCents,
    required int monthEndCents,
  }) = _BalanceHeaderDto;

  factory fromJson(Map<String, Object?> json) =>
      _$BalanceHeaderDtoFromJson(json);
}

/// A `public.provision_matches` row (links only, rejections left out).
@freezed
abstract class ProvisionMatchDto with _$ProvisionMatchDto {
  const factory({required String transactionId, required String provisionId}) =
      _ProvisionMatchDto;

  factory fromJson(Map<String, Object?> json) =>
      _$ProvisionMatchDtoFromJson(json);

  /// The columns to select.
  static const columns = 'transaction_id, provision_id';
}
