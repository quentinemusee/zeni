import 'package:freezed_annotation/freezed_annotation.dart';
import 'package:zeni/features/accounts/domain/entities/account_kind.dart';
import 'package:zeni/features/accounts/domain/entities/bank_connection.dart';

part 'accounts_dtos.freezed.dart';
part 'accounts_dtos.g.dart';

/// A `public.accounts` row as returned by Supabase.
@freezed
abstract class AccountDto with _$AccountDto {
  const factory({
    required String id,
    required String ownerSpaceId,
    required AccountKind kind,
    required String name,
    required String currency,
    required int balanceCents,
    String? connectionId,
    String? institutionName,
    String? ibanMasked,
    DateTime? balanceAt,
    int? expectedBalanceCents,
    @Default(false) bool isCard,
  }) = _AccountDto;

  factory fromJson(Map<String, Object?> json) => _$AccountDtoFromJson(json);

  /// The columns to select.
  static const columns =
      'id, owner_space_id, connection_id, kind, name, institution_name, '
      'iban_masked, currency, balance_cents, balance_at, '
      'expected_balance_cents, is_card';
}

/// A `public.bank_connections` row as returned by Supabase.
@freezed
abstract class BankConnectionDto with _$BankConnectionDto {
  const factory({
    required String id,
    required String institutionName,
    required String institutionCountry,
    required DateTime consentExpiresAt,
    required BankConnectionStatus status,
    DateTime? lastSyncedAt,
  }) = _BankConnectionDto;

  factory fromJson(Map<String, Object?> json) =>
      _$BankConnectionDtoFromJson(json);

  /// The columns to select.
  static const columns =
      'id, institution_name, institution_country, consent_expires_at, '
      'status, last_synced_at';
}

/// A `public.v_net_worth` row as returned by Supabase.
@freezed
abstract class NetWorthDto with _$NetWorthDto {
  const factory({
    required String spaceId,
    required AccountKind kind,
    required String currency,
    required int balanceCents,
    required int accountCount,
    int? expectedBalanceCents,
  }) = _NetWorthDto;

  factory fromJson(Map<String, Object?> json) => _$NetWorthDtoFromJson(json);

  /// The columns to select.
  static const columns =
      'space_id, kind, currency, balance_cents, account_count, '
      'expected_balance_cents';
}

/// A `public.v_converted_net_worth` row as returned by Supabase.
@freezed
abstract class ConvertedNetWorthDto with _$ConvertedNetWorthDto {
  const factory({
    required String spaceId,
    required String currency,
    required int totalCents,
    required DateTime ratesOn,
    required List<String> leftOut,
  }) = _ConvertedNetWorthDto;

  factory fromJson(Map<String, Object?> json) =>
      _$ConvertedNetWorthDtoFromJson(json);

  /// The columns to select.
  static const columns = 'space_id, currency, total_cents, rates_on, left_out';
}

/// A bank as returned by the `bank-institutions` function.
@freezed
abstract class InstitutionDto with _$InstitutionDto {
  const factory({
    required String name,
    required String country,
    String? logoUrl,
  }) = _InstitutionDto;

  factory fromJson(Map<String, Object?> json) => _$InstitutionDtoFromJson(json);
}
