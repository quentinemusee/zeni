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
    @Default(false) bool combinedView,
    @Default('common_balanced') String sharedExpenseMode,
    String? name,
    Map<String, int>? expenseSplit,
    String? mainCurrency,
    @Default(false) bool mainCurrencyChosen,
  }) = _SpaceDto;

  factory fromJson(Map<String, Object?> json) => _$SpaceDtoFromJson(json);

  /// The columns every server has.
  static const columnsBeforeCurrencies =
      'id, kind, name, budget_month_start_day, combined_view, '
      'shared_expense_mode, expense_split';

  /// The columns to select.
  static const columns =
      '$columnsBeforeCurrencies, main_currency, main_currency_chosen';
}

/// Converts [SharedExpenseMode] to and from its Postgres name.
extension SharedExpenseModeCodec on SharedExpenseMode {
  /// The Postgres enum value.
  String get dbName => switch (this) {
    SharedExpenseMode.commonBalanced => 'common_balanced',
    SharedExpenseMode.commonUnbalanced => 'common_unbalanced',
    SharedExpenseMode.ignore => 'ignore',
  };

  /// The mode named [name] in Postgres.
  static SharedExpenseMode parse(String name) =>
      SharedExpenseMode.values.firstWhere((mode) => mode.dbName == name);
}
