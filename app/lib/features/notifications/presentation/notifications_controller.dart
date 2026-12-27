import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:zeni/core/result/failure.dart';
import 'package:zeni/core/result/result.dart';
import 'package:zeni/features/notifications/data/notifications_data_providers.dart';
import 'package:zeni/features/notifications/domain/entities/alert_settings.dart';

part 'notifications_controller.g.dart';

/// Changes what the user wants to be told; the error of the state is a
/// [Failure].
@riverpod
class NotificationsController extends _$NotificationsController {
  @override
  FutureOr<void> build() {}

  /// Changes the settings: they show at once, and come back as they were
  /// when the server refuses.
  Future<void> change(
    AlertSettings Function(AlertSettings settings) change,
  ) async {
    state = const AsyncLoading();
    final result = await ref
        .read(notificationsRepositoryProvider)
        .changeSettings(change);
    if (!ref.mounted) return;
    state = switch (result) {
      Ok() => const AsyncData(null),
      Err(:final failure) => AsyncError(failure, StackTrace.current),
    };
  }
}
