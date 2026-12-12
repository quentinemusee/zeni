import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:google_sign_in/google_sign_in.dart';

/// A Google ID token and the raw nonce whose SHA-256 it embeds.
typedef GoogleIdToken = ({String idToken, String rawNonce});

/// Obtains a Google ID token through Android Credential Manager.
class GoogleIdTokenSource {
  /// Creates the source. [_serverClientId] is the OAuth "Web application"
  /// client id that Supabase validates the token against.
  new({
    required this._serverClientId,
    GoogleSignIn? googleSignIn,
    Random? random,
  }) : _googleSignIn = googleSignIn ?? GoogleSignIn.instance,
       _random = random ?? Random.secure();

  final String _serverClientId;
  final GoogleSignIn _googleSignIn;
  final Random _random;

  // google_sign_in may only be initialized once per process, so the nonce is
  // generated once too; Supabase checks it against the token.
  Future<String>? _rawNonce;

  /// Shows the account picker and returns an ID token.
  ///
  /// Throws a [GoogleSignInException] (for example `canceled`) on failure.
  Future<GoogleIdToken> obtain() async {
    final rawNonce = await (_rawNonce ??= _initialize());
    final account = await _googleSignIn.authenticate();
    final idToken = account.authentication.idToken;
    if (idToken == null) {
      throw const GoogleSignInException(
        code: GoogleSignInExceptionCode.unknownError,
        description: 'No ID token returned',
      );
    }
    return (idToken: idToken, rawNonce: rawNonce);
  }

  /// Forgets the selected account so that the picker shows up next time.
  Future<void> signOut() async {
    if (_rawNonce == null) return;
    await _googleSignIn.signOut();
  }

  Future<String> _initialize() async {
    final rawNonce = base64Url.encode(
      List<int>.generate(32, (_) => _random.nextInt(256)),
    );
    await _googleSignIn.initialize(
      serverClientId: _serverClientId,
      nonce: sha256.convert(utf8.encode(rawNonce)).toString(),
    );
    return rawNonce;
  }
}
