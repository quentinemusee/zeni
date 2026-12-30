import 'package:meta/meta.dart';
import 'package:zeni/core/money/money.dart';

/// Whether a space belongs to one user or is shared by several members.
enum SpaceKind {
  /// The user's own space, created at sign-up.
  personal,

  /// A space shared by several members.
  shared,
}

/// What a personal expense marked as common does in a shared space.
enum SharedExpenseMode {
  /// It counts in the common budget and creates a debt between members.
  commonBalanced,

  /// It counts in the common budget, without debt.
  commonUnbalanced,

  /// Only the common accounts feed the common budget.
  ignore,
}

/// A space: everything (accounts, budgets, goals) belongs to one.
@immutable
final class Space {
  /// Creates a space.
  const new({
    required this.id,
    required this.kind,
    this.name,
    this.budgetMonthStartDay = 1,
    this.combinedView = false,
    this.sharedExpenseMode = SharedExpenseMode.commonBalanced,
    this.expenseSplit,
    this.givenCurrency,
    this.mainCurrencyChosen = false,
  });

  /// The space id.
  final String id;

  /// Personal or shared.
  final SpaceKind kind;

  /// The name of a shared space; `null` for the personal space, whose label
  /// is translated by the interface.
  final String? name;

  /// The day of the month on which the budget month starts.
  final int budgetMonthStartDay;

  /// Whether every member agreed to add the accounts they show to the
  /// space's balance.
  final bool combinedView;

  /// What a personal expense marked as common does.
  final SharedExpenseMode sharedExpenseMode;

  /// The agreed percentage of each member in a shared expense, by user id;
  /// null for equal parts.
  final Map<String, int>? expenseSplit;

  /// The main currency the server gave: the one of what the space plans
  /// (budgets, goals, provisions, contributions). `null` from a server that
  /// has none yet.
  final Currency? givenCurrency;

  /// Whether a member chose the main currency; it follows the current
  /// accounts of the space otherwise.
  final bool mainCurrencyChosen;

  /// The main currency: the euro when the server gave none.
  Currency get mainCurrency => givenCurrency ?? Currency.eur;

  /// Whether this is the user's personal space.
  bool get isPersonal => kind == SpaceKind.personal;

  @override
  bool operator ==(Object other) =>
      other is Space &&
      other.id == id &&
      other.kind == kind &&
      other.name == name &&
      other.budgetMonthStartDay == budgetMonthStartDay &&
      other.combinedView == combinedView &&
      other.sharedExpenseMode == sharedExpenseMode &&
      other.givenCurrency == givenCurrency &&
      other.mainCurrencyChosen == mainCurrencyChosen &&
      sameSplit(other.expenseSplit, expenseSplit);

  @override
  int get hashCode => Object.hash(
    id,
    kind,
    name,
    budgetMonthStartDay,
    combinedView,
    sharedExpenseMode,
    expenseSplit?.length,
    givenCurrency,
    mainCurrencyChosen,
  );

  @override
  String toString() => 'Space($id, $kind, $name)';
}

/// Whether two default splits give every member the same part.
bool sameSplit(Map<String, int>? a, Map<String, int>? b) {
  if (a == null || b == null) return a == b;
  return a.length == b.length &&
      a.entries.every((entry) => b[entry.key] == entry.value);
}

/// [spaces] in the order they show: the personal one first, then by name.
List<Space> sortedSpaces(Iterable<Space> spaces) => [...spaces]
  ..sort((a, b) {
    if (a.isPersonal != b.isPersonal) return a.isPersonal ? -1 : 1;
    return (a.name ?? '').toLowerCase().compareTo((b.name ?? '').toLowerCase());
  });

/// The space to show among [spaces]: the one with [selectedId] if the user
/// is still a member, else the personal one; `null` until they are synced.
Space? shownSpace(Iterable<Space> spaces, String? selectedId) =>
    spaces.where((space) => space.id == selectedId).firstOrNull ??
    spaces.where((space) => space.isPersonal).firstOrNull;
