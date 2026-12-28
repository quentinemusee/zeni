import 'package:freezed_annotation/freezed_annotation.dart';

part 'imports_dtos.freezed.dart';
part 'imports_dtos.g.dart';

/// A `public.account_imports` row.
@freezed
abstract class AccountImportDto with _$AccountImportDto {
  const factory({
    required String id,
    required String accountId,
    required DateTime createdAt,
    required int addedCount,
  }) = _AccountImportDto;

  factory fromJson(Map<String, Object?> json) =>
      _$AccountImportDtoFromJson(json);

  /// The columns to select.
  static const columns = 'id, account_id, created_at, added_count';
}

/// What `public.preview_import` answers.
@freezed
abstract class ImportPreviewDto with _$ImportPreviewDto {
  const factory({
    required List<KnownLineDto> known,
    required int balanceCents,
    required DateTime countedUntil,
  }) = _ImportPreviewDto;

  factory fromJson(Map<String, Object?> json) =>
      _$ImportPreviewDtoFromJson(json);
}

/// A line that the account already has.
@freezed
abstract class KnownLineDto with _$KnownLineDto {
  const factory({required int line}) = _KnownLineDto;

  factory fromJson(Map<String, Object?> json) => _$KnownLineDtoFromJson(json);
}
