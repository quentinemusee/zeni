import 'package:freezed_annotation/freezed_annotation.dart';

part 'contributions_dtos.freezed.dart';
part 'contributions_dtos.g.dart';

/// Everything the server tells of the contributions of a space, as the cache
/// keeps it.
@freezed
abstract class ContributionsDto with _$ContributionsDto {
  const factory({
    required List<ContributionPlanDto> plans,
    required List<NeedItemDto> need,
    required List<MemberContributionDto> members,
    required List<ContributionTransferDto> transfers,
  }) = _ContributionsDto;

  factory fromJson(Map<String, Object?> json) =>
      _$ContributionsDtoFromJson(json);
}

/// A `public.contribution_plans` row; without a mode, nothing is asked from
/// then on.
@freezed
abstract class ContributionPlanDto with _$ContributionPlanDto {
  const factory({
    required DateTime validFrom,
    String? mode,
    int? needCents,
    int? computedCents,
    String? currency,
    int? dueDay,
    Map<String, int>? shares,
  }) = _ContributionPlanDto;

  factory fromJson(Map<String, Object?> json) =>
      _$ContributionPlanDtoFromJson(json);

  /// The columns to select.
  static const columns =
      'valid_from, mode, need_cents, computed_cents, currency, due_day, shares';
}

/// A `public.contribution_need` row.
@freezed
abstract class NeedItemDto with _$NeedItemDto {
  const factory({
    required String kind,
    required String itemId,
    required String currency,
    required int amountCents,
  }) = _NeedItemDto;

  factory fromJson(Map<String, Object?> json) => _$NeedItemDtoFromJson(json);
}

/// A `public.contribution_months` row.
@freezed
abstract class MemberContributionDto with _$MemberContributionDto {
  const factory({
    required DateTime month,
    required String currency,
    required int receivedCents,
    required int extraCents,
    required bool isLate,
    String? userId,
    int? expectedCents,
    DateTime? dueOn,
    DateTime? arrivedOn,
  }) = _MemberContributionDto;

  factory fromJson(Map<String, Object?> json) =>
      _$MemberContributionDtoFromJson(json);
}

/// A `public.contribution_transfers` row.
@freezed
abstract class ContributionTransferDto with _$ContributionTransferDto {
  const factory({
    required String transactionId,
    required String status,
    required bool exceptional,
    String? userId,
    DateTime? month,
  }) = _ContributionTransferDto;

  factory fromJson(Map<String, Object?> json) =>
      _$ContributionTransferDtoFromJson(json);
}
