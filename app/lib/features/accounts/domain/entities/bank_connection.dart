import 'package:meta/meta.dart';

/// The server-side state of a bank connection.
enum BankConnectionStatus {
  /// The consent is valid.
  active,

  /// The consent has expired at the bank.
  expired,

  /// The consent was revoked or closed.
  revoked,

  /// The connection is in error.
  error,
}

/// What the interface shows about a consent.
enum ConsentState {
  /// Valid for more than [BankConnection.reminderDays] days.
  valid,

  /// Expires within [BankConnection.reminderDays] days: offer to reconnect.
  expiringSoon,

  /// No longer valid: sync is stopped until the user reconnects.
  expired,
}

/// A consent given to a bank, through which accounts are synced.
@immutable
final class BankConnection {
  /// Creates a bank connection.
  const new({
    required this.id,
    required this.institutionName,
    required this.institutionCountry,
    required this.consentExpiresAt,
    required this.status,
    this.lastSyncedAt,
  });

  /// Days before expiry from which the reconnection is offered.
  static const reminderDays = 7;

  /// The connection id.
  final String id;

  /// The bank name, as listed by the provider.
  final String institutionName;

  /// The bank's country (ISO 3166 alpha-2).
  final String institutionCountry;

  /// When the consent expires.
  final DateTime consentExpiresAt;

  /// The server-side status.
  final BankConnectionStatus status;

  /// The last successful sync.
  final DateTime? lastSyncedAt;

  /// The consent state at [now].
  ConsentState consentState(DateTime now) {
    if (status != BankConnectionStatus.active ||
        !consentExpiresAt.isAfter(now)) {
      return ConsentState.expired;
    }
    if (consentExpiresAt.difference(now) <=
        const Duration(days: reminderDays)) {
      return ConsentState.expiringSoon;
    }
    return ConsentState.valid;
  }

  /// Whole days left before expiry at [now], never negative.
  int daysLeft(DateTime now) {
    final left = consentExpiresAt.difference(now);
    return left.isNegative ? 0 : (left.inHours / 24).ceil();
  }

  @override
  bool operator ==(Object other) =>
      other is BankConnection &&
      other.id == id &&
      other.institutionName == institutionName &&
      other.institutionCountry == institutionCountry &&
      other.consentExpiresAt == consentExpiresAt &&
      other.status == status &&
      other.lastSyncedAt == lastSyncedAt;

  @override
  int get hashCode => Object.hash(
    id,
    institutionName,
    institutionCountry,
    consentExpiresAt,
    status,
    lastSyncedAt,
  );

  @override
  String toString() => 'BankConnection($id, $institutionName, $status)';
}
