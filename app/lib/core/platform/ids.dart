import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:uuid/uuid.dart';

part 'ids.g.dart';

/// Makes the ids the phone gives to what it sends later: the server takes
/// each of them once.
class Ids {
  /// Creates the source of ids.
  const new();

  /// An id nobody has used.
  String next() => const Uuid().v4();
}

@Riverpod(keepAlive: true)
Ids ids(Ref ref) => const Ids();
