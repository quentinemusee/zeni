import 'package:zeni/core/money/money.dart';
import 'package:zeni/core/result/failure.dart';
import 'package:zeni/core/result/result.dart';
import 'package:zeni/features/auth/domain/repositories/auth_repository.dart';
import 'package:zeni/features/auth/domain/repositories/profile_repository.dart';

/// Saves what the signed-in user earns a month, and who sees it: nobody else
/// ever changes either.
final class ChangeIncome {
  /// Creates the use case.
  const new(this._auth, this._profile);

  final AuthRepository _auth;
  final ProfileRepository _profile;

  /// Saves [income], `null` when they do not say it. The members of their
  /// spaces see it when [isShown].
  Future<Result<void, Failure>> call(Money? income, {required bool isShown}) {
    final userId = _auth.currentUserId;
    if (userId == null) {
      return Future.syncValue(const Err(UnauthorizedFailure()));
    }
    if (income != null && income.isNegative) {
      return Future.syncValue(const Err(InvalidInputFailure()));
    }
    // Without an income, there is nothing to show: the next one starts hidden.
    return _profile.updateIncome(
      userId,
      income,
      isShown: isShown && income != null,
    );
  }
}
