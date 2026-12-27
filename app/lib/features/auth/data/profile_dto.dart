import 'package:freezed_annotation/freezed_annotation.dart';

part 'profile_dto.freezed.dart';
part 'profile_dto.g.dart';

/// A `public.profiles` row as returned by Supabase.
@freezed
abstract class ProfileDto with _$ProfileDto {
  const factory({
    required String id,
    required String displayName,
    String? avatarUrl,
    String? locale,
    int? monthlyIncomeCents,
    @Default(false) bool incomeVisible,
  }) = _ProfileDto;

  factory fromJson(Map<String, Object?> json) => _$ProfileDtoFromJson(json);

  /// The columns to select.
  static const columns =
      'id, display_name, avatar_url, locale, monthly_income_cents, '
      'income_visible';
}
