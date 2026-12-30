import 'dart:async';
import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:zeni/core/database/waiting_database.dart';
import 'package:zeni/core/storage/local_flags.dart';
import 'package:zeni/features/late_changes/domain/entities/waiting_change.dart';
import 'package:zeni/features/late_changes/domain/repositories/waiting_changes_repository.dart';

/// [WaitingChangesRepository] in the encrypted file of [WaitingDatabase].
class DriftWaitingChangesRepository implements WaitingChangesRepository {
  /// Creates the repository.
  new(this._database, this._flags, {this._lasts = _always});

  static Future<bool> _always() async => true;

  final WaitingDatabase _database;

  /// What the server said it takes late is no secret and belongs to no
  /// user: it is remembered beside the file, which only exists while
  /// something waits.
  final LocalFlags _flags;

  /// Whether what is kept outlives the app: when it does not, nothing is
  /// taken late, whatever the server says.
  final Future<bool> Function() _lasts;
  final _kindsSaved = StreamController<Set<ChangeKind>>.broadcast();

  $WaitingChangesTableTable get _table => _database.waitingChangesTable;

  SimpleSelectStatement<$WaitingChangesTableTable, WaitingChangeRow>
  get _inOrder =>
      _database.select(_table)
        ..orderBy([(table) => OrderingTerm.asc(table.seq)]);

  @override
  Stream<List<WaitingChange>> watch() =>
      _inOrder.watch().map((rows) => rows.map(_change).toList());

  @override
  Future<List<WaitingChange>> all() async =>
      (await _inOrder.get()).map(_change).toList();

  /// What [row] keeps. A row that cannot be read is not dropped: it comes
  /// back to the user as lost.
  static WaitingChange _change(WaitingChangeRow row) {
    Object? payload;
    try {
      payload = jsonDecode(row.payload);
    } on FormatException {
      payload = null;
    }
    final change = Change.fromJson(payload);
    final state = ChangeState.values
        .where((state) => state.name == row.state)
        .firstOrNull;
    final isLost = change is LostChanges || state == null;
    return WaitingChange(
      id: row.id,
      userId: row.userId,
      madeAt: row.madeAt,
      change: isLost ? const LostChanges() : change,
      state: isLost ? .returned : state,
      left: row.left,
      attempts: row.attempts,
      word: isLost ? .lost : ChangeWord.of(row.word),
    );
  }

  static WaitingChangesTableCompanion _row(WaitingChange change) =>
      WaitingChangesTableCompanion(
        id: Value(change.id),
        userId: Value(change.userId),
        kind: Value(change.change.kind?.name ?? ChangeWord.lost.wire),
        target: Value(change.target),
        payload: Value(jsonEncode(change.change.toJson())),
        madeAt: Value(change.madeAt),
        state: Value(change.state.name),
        left: Value(change.left),
        attempts: Value(change.attempts),
        word: Value(change.word?.wire),
      );

  @override
  Future<void> add(WaitingChange change) =>
      _database.into(_table).insert(_row(change));

  @override
  Future<void> replace(WaitingChange change) => (_database.update(
    _table,
  )..where((row) => row.id.equals(change.id))).write(_row(change));

  @override
  Future<void> remove(Iterable<String> ids) async {
    final gone = ids.toList();
    if (gone.isEmpty) return;
    await (_database.delete(_table)..where((row) => row.id.isIn(gone))).go();
  }

  @override
  Future<bool> replaceUnsent(WaitingChange change) async {
    final written =
        await (_database.update(_table)
              ..where((row) => row.id.equals(change.id) & _isUnsent(row)))
            .write(_row(change));
    return written > 0;
  }

  @override
  Future<bool> removeUnsent(String id) async {
    final gone = await (_database.delete(
      _table,
    )..where((row) => row.id.equals(id) & _isUnsent(row))).go();
    return gone > 0;
  }

  /// One statement decides and writes: nothing leaves in between.
  static Expression<bool> _isUnsent($WaitingChangesTableTable row) =>
      row.left.equals(false) & row.state.equals(ChangeState.waiting.name);

  @override
  Future<void> mark(
    String id, {
    required ChangeState state,
    ChangeWord? word,
    int? attempts,
  }) => (_database.update(_table)..where((row) => row.id.equals(id))).write(
    WaitingChangesTableCompanion(
      state: Value(state.name),
      word: Value(word?.wire),
      attempts: attempts == null ? const Value.absent() : Value(attempts),
    ),
  );

  @override
  Future<WaitingChange?> leave(String id) => _database.transaction(() async {
    final left =
        await (_database.update(_table)..where(
              (row) =>
                  row.id.equals(id) &
                  row.state.equals(ChangeState.waiting.name),
            ))
            .writeReturning(
              WaitingChangesTableCompanion(
                state: Value(ChangeState.sending.name),
                left: const Value(true),
              ),
            );
    // What cannot be read is told, never sent.
    final change = left.map(_change).firstOrNull;
    return change == null || change.state != .sending ? null : change;
  });

  /// The flag that remembers that the server takes [kind] late.
  static String flag(ChangeKind kind) => 'offline.${kind.name}';

  @override
  Stream<Set<ChangeKind>> watchKinds() async* {
    yield await kinds();
    yield* _kindsSaved.stream;
  }

  @override
  Future<Set<ChangeKind>> kinds() async =>
      await _lasts() ? await _saved() : const {};

  Future<Set<ChangeKind>> _saved() async => {
    for (final kind in ChangeKind.values)
      if (await _flags.read(flag(kind))) kind,
  };

  @override
  Future<void> saveKinds(Set<ChangeKind> kinds) async {
    final known = await _saved();
    // Told at every sync: nothing to say when nothing moved.
    if (known.length == kinds.length && known.containsAll(kinds)) return;
    for (final kind in ChangeKind.values) {
      await _flags.write(flag(kind), value: kinds.contains(kind));
    }
    _kindsSaved.add(await this.kinds());
  }

  /// Stops telling what the server takes.
  Future<void> close() => _kindsSaved.close();
}
