import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:zeni/core/platform/crash_reports.dart';

part 'crash_reporting.g.dart';

/// What becomes of the reports of crashes, as the user decides.
@Riverpod(keepAlive: true)
class CrashReporting extends _$CrashReporting {
  @override
  Future<CrashReportStatus> build() => ref.watch(crashReportsProvider).status();

  /// Lets the reports leave the phone from now on, or deletes them.
  Future<void> turn({required bool on}) async {
    final status = await ref.read(crashReportsProvider).turn(on: on);
    if (ref.mounted) state = AsyncData(status);
  }
}
