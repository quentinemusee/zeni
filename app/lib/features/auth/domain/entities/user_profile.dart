import 'package:meta/meta.dart';
import 'package:zeni/core/money/money.dart';
import 'package:zeni/features/auth/domain/entities/app_language.dart';

/// The public profile of a signed-in user.
@immutable
final class UserProfile {
  /// Creates a profile.
  const new({
    required this.id,
    required this.displayName,
    this.avatarUrl,
    this.language = AppLanguage.system,
    this.income,
    this.showsIncome = false,
  });

  /// The user id (same as the authentication id).
  final String id;

  /// The name shown to the user and, later, to fellow space members.
  final String displayName;

  /// The Google avatar, if any.
  final String? avatarUrl;

  /// The interface language.
  final AppLanguage language;

  /// What they earn a month, if they said it: it only serves to divide what
  /// a joint account needs.
  final Money? income;

  /// Whether the members of their spaces see [income].
  final bool showsIncome;

  /// The first word of [displayName], used in greetings.
  String get firstName {
    final trimmed = displayName.trim();
    if (trimmed.isEmpty) return '';
    return trimmed.split(RegExp(r'\s+')).first;
  }

  /// A copy with the given fields replaced.
  UserProfile copyWith({String? displayName, AppLanguage? language}) =>
      UserProfile(
        id: id,
        displayName: displayName ?? this.displayName,
        avatarUrl: avatarUrl,
        language: language ?? this.language,
        income: income,
        showsIncome: showsIncome,
      );

  @override
  bool operator ==(Object other) =>
      other is UserProfile &&
      other.id == id &&
      other.displayName == displayName &&
      other.avatarUrl == avatarUrl &&
      other.language == language &&
      other.income == income &&
      other.showsIncome == showsIncome;

  @override
  int get hashCode =>
      Object.hash(id, displayName, avatarUrl, language, income, showsIncome);

  @override
  String toString() => 'UserProfile($id, $displayName, $language)';
}
