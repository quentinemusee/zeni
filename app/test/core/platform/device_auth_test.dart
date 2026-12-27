import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:local_auth/local_auth.dart';
import 'package:local_auth_android/local_auth_android.dart';
import 'package:mocktail/mocktail.dart';
import 'package:zeni/core/platform/device_auth.dart';

class MockLocalAuthentication extends Mock implements LocalAuthentication;

/// What the phone answers, as the plugin passes it on.
void main() {
  late MockLocalAuthentication plugin;
  late DeviceAuth deviceAuth;

  setUp(() {
    plugin = MockLocalAuthentication();
    deviceAuth = DeviceAuth(plugin);
  });

  Future<bool> authenticate() => plugin.authenticate(
    localizedReason: any(named: 'localizedReason'),
    authMessages: any(named: 'authMessages'),
  );

  Future<DeviceAuthResult> ask() =>
      deviceAuth.ask(title: 'Unlock', reason: 'To look', cancel: 'Cancel');

  test('asks with its own words, for a finger or a code', () async {
    when(authenticate).thenAnswer((_) async => true);
    expect(await ask(), DeviceAuthResult.granted);
    final words = verify(
      () => plugin.authenticate(
        localizedReason: captureAny(named: 'localizedReason'),
        authMessages: captureAny(named: 'authMessages'),
      ),
    ).captured;
    expect(words.first, 'To look');
    final messages =
        (words.last as Iterable<AuthMessages>).single as AndroidAuthMessages;
    expect(messages.signInTitle, 'Unlock');
    expect(messages.signInHint, isEmpty);
    expect(messages.cancelButton, 'Cancel');
  });

  test('tells who refused from who could not answer', () async {
    when(authenticate).thenAnswer((_) async => false);
    expect(await ask(), DeviceAuthResult.refused);
    for (final (code, result) in [
      (LocalAuthExceptionCode.userCanceled, DeviceAuthResult.refused),
      (LocalAuthExceptionCode.biometricLockout, DeviceAuthResult.refused),
      (LocalAuthExceptionCode.uiUnavailable, DeviceAuthResult.refused),
      (LocalAuthExceptionCode.systemCanceled, DeviceAuthResult.interrupted),
      (LocalAuthExceptionCode.noCredentialsSet, DeviceAuthResult.unavailable),
    ]) {
      when(authenticate).thenThrow(LocalAuthException(code: code));
      expect(await ask(), result, reason: '$code');
    }
    when(authenticate).thenThrow(PlatformException(code: 'channel-error'));
    expect(await ask(), DeviceAuthResult.refused);
  });
}
