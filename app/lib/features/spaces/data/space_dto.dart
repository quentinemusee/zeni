import 'package:freezed_annotation/freezed_annotation.dart';
import 'package:zeni/features/spaces/domain/entities/space.dart';

part 'space_dto.freezed.dart';
part 'space_dto.g.dart';

/// A `public.spaces` row as returned by Supabase.
@freezed
abstract class SpaceDto with _$SpaceDto {
  const factory({
    required String id,
    required SpaceKind kind,
    required int budgetMonthStartDay,
    String? name,
  }) = _SpaceDto;

  factory fromJson(Map<String, Object?> json) => _$SpaceDtoFromJson(json);

  /// The columns to select.
  static const columns = 'id, kind, name, budget_month_start_day';
}
