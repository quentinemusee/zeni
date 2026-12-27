import 'package:meta/meta.dart';
import 'package:zeni/core/money/money.dart';

/// What the user can be told, each turned on or off on its own.
enum AlertKind {
  /// A budget reaches one of its thresholds.
  budgets,

  /// The access to a bank ends soon.
  banks,

  /// A change of a shared space waits for the user.
  requests,

  /// Another member changed a shared space.
  changes,

  /// An expense started to come back every month.
  subscriptions,

  /// What the user pays each month to a joint account did not arrive.
  contributions,

  /// A budget month is over: how it went.
  months,
}

/// What the user wants to be told.
///
/// The thresholds of a budget are percentages of it. A budget without its
/// own follows the usual ones, now and when they change.
@immutable
final class AlertSettings {
  /// Creates the settings.
  const new({
    required this.kinds,
    required this.thresholds,
    this.ownThresholds = const {},
    this.mutedSpaces = const {},
    this.largeExpense,
    this.discreet = false,
    this.unsupported = const {},
  });

  /// How many thresholds a budget can have.
  static const maxThresholds = 10;

  /// The highest threshold.
  static const maxPercent = 999;

  static final _percentInput = RegExp(r'^(\d{1,3})\s*%?$');

  /// What is turned on.
  final Set<AlertKind> kinds;

  /// The usual thresholds, in ascending order; none when empty.
  final List<int> thresholds;

  /// The thresholds of the budgets that have their own, by budget id.
  final Map<String, List<int>> ownThresholds;

  /// The spaces whose budgets stay silent.
  final Set<String> mutedSpaces;

  /// Expenses are told from this amount on; null: never.
  final Money? largeExpense;

  /// Whether the phone tells no amount: its locked screen can be seen.
  final bool discreet;

  /// What the server cannot tell yet: the app can be updated before it.
  final Set<AlertKind> unsupported;

  /// Reads a threshold typed by the user, `null` when it is not one.
  static int? parsePercent(String text) {
    final digits = _percentInput.firstMatch(text.trim())?.group(1);
    final percent = digits == null ? 0 : int.parse(digits);
    return percent == 0 ? null : percent;
  }

  /// Whether the user wants to be told about [kind]; what the server does not
  /// know cannot have been turned off.
  bool tells(AlertKind kind) =>
      kinds.contains(kind) || unsupported.contains(kind);

  /// The thresholds [budgetId] follows.
  List<int> thresholdsOf(String budgetId) =>
      ownThresholds[budgetId] ?? thresholds;

  /// These settings with [kind] turned on or off.
  AlertSettings withKind(AlertKind kind, {required bool on}) =>
      _copy(kinds: on ? {...kinds, kind} : ({...kinds}..remove(kind)));

  /// These settings with the threshold [percent] added or taken away, among
  /// the usual ones or for [budgetId] only.
  AlertSettings withThreshold(
    int percent, {
    required bool on,
    String? budgetId,
  }) {
    final before = budgetId == null ? thresholds : thresholdsOf(budgetId);
    final after = [
      ...before.where((other) => other != percent),
      if (on) percent,
    ]..sort();
    return budgetId == null
        ? _copy(thresholds: after)
        : _copy(ownThresholds: {...ownThresholds, budgetId: after});
  }

  /// These settings with the usual thresholds again for [budgetId].
  AlertSettings withUsualThresholds(String budgetId) =>
      _copy(ownThresholds: {...ownThresholds}..remove(budgetId));

  /// These settings with the budgets of [spaceId] told or not.
  AlertSettings withBudgetsOf(String spaceId, {required bool on}) => _copy(
    mutedSpaces: on
        ? ({...mutedSpaces}..remove(spaceId))
        : {...mutedSpaces, spaceId},
  );

  /// These settings with the expenses told from [amount] on, or never.
  AlertSettings withLargeExpense(Money? amount) =>
      _copy(largeExpense: () => amount);

  /// These settings with the amounts kept off the locked screen, or not.
  AlertSettings withDiscretion({required bool on}) => _copy(discreet: on);

  AlertSettings _copy({
    Set<AlertKind>? kinds,
    List<int>? thresholds,
    Map<String, List<int>>? ownThresholds,
    Set<String>? mutedSpaces,
    Money? Function()? largeExpense,
    bool? discreet,
  }) => AlertSettings(
    kinds: kinds ?? this.kinds,
    thresholds: thresholds ?? this.thresholds,
    ownThresholds: ownThresholds ?? this.ownThresholds,
    mutedSpaces: mutedSpaces ?? this.mutedSpaces,
    largeExpense: largeExpense == null ? this.largeExpense : largeExpense(),
    discreet: discreet ?? this.discreet,
    unsupported: unsupported,
  );
}
