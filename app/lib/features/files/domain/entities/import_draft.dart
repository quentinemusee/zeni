import 'package:meta/meta.dart';
import 'package:zeni/core/money/money.dart';
import 'package:zeni/features/files/domain/entities/statement.dart';

/// What the server answers about the lines of a file before they are
/// imported.
@immutable
final class ImportPreview {
  /// Creates the answer.
  const new({
    required this.known,
    required this.balance,
    required this.countedUntil,
  });

  /// The numbers of the lines that the account already has.
  final Set<int> known;

  /// The balance of the account now.
  final Money balance;

  /// The last day whose operations are in [balance]: those of a later day
  /// move it.
  final DateTime countedUntil;
}

/// What becomes of a line.
enum LineChoice {
  /// It is added, unless the account has it.
  addIfNew,

  /// It is added, though the account seems to have it.
  add,

  /// It is left out, though the account does not have it.
  leaveOut,
}

/// Where the balance after an import comes from.
enum BalanceSource {
  /// The balance of the account, moved by the operations that are added.
  computed,

  /// The file.
  file,

  /// The user.
  typed,
}

/// An import before it is done: what a file brings to an account, what the
/// user keeps of it, and the balance they end up with.
@immutable
final class ImportDraft {
  /// Creates a draft, as the file gives it unless told otherwise.
  const new({
    required this.statement,
    required this.preview,
    this.changed = const {},
    this.chosenSource,
    this.typedBalance,
  });

  /// What the file says.
  final Statement statement;

  /// What the account already has.
  final ImportPreview preview;

  /// The numbers of the lines the user decided otherwise for.
  final Set<int> changed;

  /// The balance the user prefers.
  final BalanceSource? chosenSource;

  /// The balance the user typed.
  final Money? typedBalance;

  /// Whether the account already has [line].
  bool isKnown(StatementLine line) => preview.known.contains(line.number);

  /// Whether the import adds [line]: what is new, unless the user decided
  /// otherwise.
  bool isAdded(StatementLine line) =>
      isKnown(line) == changed.contains(line.number);

  /// What to ask the server for [line].
  LineChoice choiceOf(StatementLine line) =>
      switch ((added: isAdded(line), known: isKnown(line))) {
        (added: true, known: true) => LineChoice.add,
        (added: false, known: false) => LineChoice.leaveOut,
        _ => LineChoice.addIfNew,
      };

  /// The lines the import adds.
  List<StatementLine> get added => [
    for (final line in statement.lines)
      if (isAdded(line)) line,
  ];

  /// The balance that the file gives, unless the account knows a later one.
  StatedBalance? get statedBalance => switch (statement.balance) {
    final stated? when !stated.date.isBefore(preview.countedUntil) => stated,
    _ => null,
  };

  /// The balance of the account, moved by what the import adds.
  Money get computedBalance => added
      .where((line) => line.bookedAt.isAfter(preview.countedUntil))
      .fold(preview.balance, (balance, line) => balance + line.amount);

  /// Where [balance] comes from.
  BalanceSource get balanceSource =>
      chosenSource ??
      (statedBalance == null ? BalanceSource.computed : BalanceSource.file);

  /// The balance of the account after the import.
  Money get balance => switch (balanceSource) {
    BalanceSource.computed => computedBalance,
    BalanceSource.file => statedBalance!.amount,
    BalanceSource.typed => typedBalance!,
  };

  /// Adds [line], or leaves it out.
  ImportDraft toggle(StatementLine line) => ImportDraft(
    statement: statement,
    preview: preview,
    changed: changed.contains(line.number)
        ? changed.difference({line.number})
        : {...changed, line.number},
    chosenSource: chosenSource,
    typedBalance: typedBalance,
  );

  /// Ends with the balance of [source], [typed] when it comes from the user.
  ImportDraft withBalance(BalanceSource source, {Money? typed}) => ImportDraft(
    statement: statement,
    preview: preview,
    changed: changed,
    chosenSource: source,
    typedBalance: typed,
  );
}
