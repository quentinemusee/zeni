import 'package:local_auth/local_auth.dart';
import 'package:local_auth_android/local_auth_android.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'device_auth.g.dart';

/// What came out of a question of [DeviceAuth].
enum DeviceAuthResult {
  /// The owner of the phone answered.
  granted,

  /// Someone else tried, or nobody wanted to answer.
  refused,

  /// The phone took the question away, for example when its screen went off.
  interrupted,

  /// The phone has no screen lock: nobody can answer.
  unavailable,
}

/// The screen lock of the phone: its fingerprint, face or code.
class DeviceAuth {
  /// Creates the lock; [plugin] is injectable for tests.
  new([LocalAuthentication? plugin])
    : _plugin = plugin ?? LocalAuthentication();

  final LocalAuthentication _plugin;

  /// Asks for the owner of the phone, under a [title] and the [reason] why.
  ///
  /// The app must be in front: Android never answers a question asked from
  /// the background, and refuses the next ones.
  Future<DeviceAuthResult> ask({
    required String title,
    required String reason,
    required String cancel,
  }) async {
    try {
      final granted = await _plugin.authenticate(
        localizedReason: reason,
        authMessages: [
          AndroidAuthMessages(
            signInTitle: title,
            signInHint: '',
            cancelButton: cancel,
          ),
        ],
      );
      return granted ? DeviceAuthResult.granted : DeviceAuthResult.refused;
    } on LocalAuthException catch (error) {
      return switch (error.code) {
        LocalAuthExceptionCode.noCredentialsSet => DeviceAuthResult.unavailable,
        LocalAuthExceptionCode.systemCanceled => DeviceAuthResult.interrupted,
        _ => DeviceAuthResult.refused,
      };
    } on Object {
      return DeviceAuthResult.refused;
    }
  }
}

@Riverpod(keepAlive: true)
DeviceAuth deviceAuth(Ref ref) => DeviceAuth();
