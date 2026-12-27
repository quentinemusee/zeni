import 'package:freezed_annotation/freezed_annotation.dart';
import 'package:zeni/features/transactions/domain/entities/categorization_rule.dart';
import 'package:zeni/features/transactions/domain/entities/category.dart';

part 'transactions_dtos.freezed.dart';
part 'transactions_dtos.g.dart';

/// A `public.v_transactions` row as returned by Supabase.
@freezed
abstract class TransactionDto with _$TransactionDto {
  const factory({
    required String id,
    required String accountId,
    required String spaceId,
    required DateTime bookedAt,
    required int amountCents,
    required String currency,
    required String rawLabel,
    required String normalizedLabel,
    required String status,
    required int splitCount,
    required bool manuallyCategorized,
    required int version,
    String? counterparty,
    String? transferPairId,
    String? categoryId,
    String? sharedSpaceId,
    String? paidBy,
  }) = _TransactionDto;

  factory fromJson(Map<String, Object?> json) => _$TransactionDtoFromJson(json);

  /// The columns to select.
  static const columns =
      'id, account_id, space_id, booked_at, amount_cents, currency, '
      'raw_label, normalized_label, counterparty, status, transfer_pair_id, '
      'split_count, category_id, manually_categorized, version, '
      'shared_space_id, paid_by';
}

/// A `public.transaction_splits` row as returned by Supabase.
@freezed
abstract class TransactionSplitDto with _$TransactionSplitDto {
  const factory({
    required String id,
    required String transactionId,
    required String categoryId,
    required int amountCents,
  }) = _TransactionSplitDto;

  factory fromJson(Map<String, Object?> json) =>
      _$TransactionSplitDtoFromJson(json);

  /// The columns to select.
  static const columns = 'id, transaction_id, category_id, amount_cents';
}

/// A `public.categories` row as returned by Supabase.
@freezed
abstract class CategoryDto with _$CategoryDto {
  const factory({
    required String id,
    required String spaceId,
    required int position,
    required bool hidden,
    String? parentId,
    String? nameKey,
    String? name,
    String? icon,
    String? color,
    CategorySystemKind? systemKind,
    String? createdBy,
  }) = _CategoryDto;

  factory fromJson(Map<String, Object?> json) => _$CategoryDtoFromJson(json);

  /// The columns to select.
  static const columns =
      'id, space_id, parent_id, name_key, name, icon, color, system_kind, '
      'position, hidden, created_by';
}

/// A `public.categorization_rules` row as returned by Supabase.
@freezed
abstract class CategorizationRuleDto with _$CategorizationRuleDto {
  const factory({
    required String id,
    required String spaceId,
    required RuleMatchKind matchKind,
    required String pattern,
    required String categoryId,
    required int hits,
  }) = _CategorizationRuleDto;

  factory fromJson(Map<String, Object?> json) =>
      _$CategorizationRuleDtoFromJson(json);

  /// The columns to select.
  static const columns = 'id, space_id, match_kind, pattern, category_id, hits';
}
