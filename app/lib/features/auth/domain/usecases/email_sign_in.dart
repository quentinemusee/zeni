import 'package:zeni/core/result/failure.dart';
import 'package:zeni/core/result/result.dart';
import 'package:zeni/features/auth/domain/entities/auth_link.dart';
import 'package:zeni/features/auth/domain/entities/credentials.dart';
import 'package:zeni/features/auth/domain/repositories/auth_repository.dart';
import 'package:zeni/features/auth/domain/usecases/change_name.dart';

Future<Result<void, Failure>> _refuse(Failure failure) =>
    Future.syncValue(Err(failure));

/// Opens a session with an address and a password.
final class SignInWithEmail {
  /// Creates the use case.
  const new(this._auth);

  final AuthRepository _auth;

  /// Signs in with [email], typed with or without spaces around, and
  /// [password], taken as it is.
  Future<Result<void, Failure>> call({
    required String email,
    required String password,
  }) {
    final address = email.trim();
    if (!isEmailAddress(address) || password.isEmpty) {
      return _refuse(const InvalidInputFailure());
    }
    return _auth.signInWithPassword(email: address, password: password);
  }
}

/// Creates an account that signs in with an address; its password is chosen
/// once the address is confirmed.
final class CreateAccount {
  /// Creates the use case.
  const new(this._auth);

  final AuthRepository _auth;

  /// Creates the account of [name], who confirms [email] with the link sent
  /// to it.
  Future<Result<void, Failure>> call({
    required String email,
    required String name,
  }) {
    final address = email.trim();
    final shown = name.trim();
    if (!isEmailAddress(address) ||
        shown.isEmpty ||
        shown.length > ChangeName.maxLength) {
      return _refuse(const InvalidInputFailure());
    }
    return _auth.signUp(email: address, name: shown);
  }
}

/// Sends a link and a code to choose a new password.
final class AskPasswordReset {
  /// Creates the use case.
  const new(this._auth);

  final AuthRepository _auth;

  /// Sends the link to [email], if it has an account.
  Future<Result<void, Failure>> call(String email) {
    final address = email.trim();
    if (!isEmailAddress(address)) return _refuse(const InvalidInputFailure());
    return _auth.sendPasswordReset(address);
  }
}

/// Opens the session that the link of a mail stands for.
final class OpenAuthLink {
  /// Creates the use case.
  const new(this._auth);

  final AuthRepository _auth;

  /// Opens the session of [code], which only this phone may have asked for;
  /// `null` when the server refused the link.
  ///
  /// It never takes the place of another session: whoever is signed in would
  /// go on in an account that is not the one they believe.
  Future<Result<void, Failure>> call(String? code) {
    if (_auth.currentUserId != null) {
      return _refuse(const AlreadySignedInFailure());
    }
    if (code == null || code.isEmpty) {
      return _refuse(const LinkExpiredFailure());
    }
    return _auth.openLink(code);
  }
}

/// Opens the session that the code of a mail stands for.
final class OpenMailCode {
  /// Creates the use case.
  const new(this._auth);

  final AuthRepository _auth;

  /// Opens the session of [email] with the [code] of the mail that [link]
  /// tells, typed with or without spaces.
  ///
  /// Like a link, it never takes the place of another session.
  Future<Result<void, Failure>> call({
    required String email,
    required String code,
    required AuthLink link,
  }) {
    if (_auth.currentUserId != null) {
      return _refuse(const AlreadySignedInFailure());
    }
    final address = email.trim();
    if (!isEmailAddress(address)) return _refuse(const InvalidInputFailure());
    if (!MailCode.accepts(code)) return _refuse(const WrongCodeFailure());
    return _auth.openCode(
      email: address,
      code: MailCode.clean(code),
      link: link,
    );
  }
}

/// Gives a password to the user that a link or a code has just signed in.
final class ChoosePassword {
  /// Creates the use case.
  const new(this._auth);

  final AuthRepository _auth;

  /// Saves [password].
  Future<Result<void, Failure>> call(String password) {
    if (!PasswordRule.accepts(password)) {
      return _refuse(const WeakPasswordFailure());
    }
    return _auth.setPassword(password);
  }
}

/// Replaces the password of the signed-in user.
final class ChangePassword {
  /// Creates the use case.
  const new(this._auth);

  final AuthRepository _auth;

  /// Replaces the [current] password with [next], which must be another one.
  Future<Result<void, Failure>> call({
    required String current,
    required String next,
  }) {
    if (current.isEmpty) return _refuse(const WrongCredentialsFailure());
    if (!PasswordRule.accepts(next) || next == current) {
      return _refuse(const WeakPasswordFailure());
    }
    return _auth.changePassword(current: current, next: next);
  }
}
