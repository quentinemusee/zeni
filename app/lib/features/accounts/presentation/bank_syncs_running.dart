import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'bank_syncs_running.g.dart';

/// How many manual bank syncs are running; pages show placeholders while one
/// is.
@Riverpod(keepAlive: true)
class BankSyncsRunning extends _$BankSyncsRunning {
  @override
  int build() => 0;

  /// Runs [sync], counted as running until it ends.
  Future<T> track<T>(Future<T> Function() sync) async {
    state++;
    try {
      return await sync();
    } finally {
      if (ref.mounted) state--;
    }
  }
}
