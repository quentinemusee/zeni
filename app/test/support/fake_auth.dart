part of 'fake_supabase.dart';

/// Accounts with a password, as Supabase Auth runs them once it is set to
/// have addresses confirmed: nothing it answers tells whether an address has
/// an account, and a link only works on the phone that asked for it.
extension _FakeEmailAuth on FakeSupabase {
  static const _minLength = 10;

  /// The pages the links of the mails may lead to: the others are refused, as
  /// by the list of redirect URLs of the project.
  static final _pages = RegExp(
    r'^https://zeni-83bc3\.web\.app(/dev)?/auth/(confirm|reset)$',
  );

  Object? _emailAuth(String name, Map<String, String> query, Row body) {
    final address = body['email'];
    switch ((name, query['grant_type'])) {
      case ('signup', _):
        final password = _acceptable(body['password']);
        final account = emailAccounts['$address'];
        // An address that has an account gets the same answer, and no mail.
        // The one that waits for its link keeps what was given first.
        if (account == null || !account.isConfirmed) {
          final about = body['data'];
          emailAccounts['$address'] ??= FakeEmailAccount(
            password: password,
            name: about is Row ? '${about['full_name']}' : '',
            isConfirmed: false,
          );
          _send('signup', '$address', query, body);
        }
        return {
          'id': 'pending',
          'aud': 'authenticated',
          'email': address,
          'created_at': '2026-12-16T10:00:00Z',
        };
      case ('resend', _):
        final account = emailAccounts['$address'];
        if (account != null && !account.isConfirmed) {
          _send('signup', '$address', query, body);
        }
        return const <String, Object?>{};
      case ('recover', _):
        if (emailAccounts.containsKey('$address')) {
          _send('recovery', '$address', query, body);
        }
        return const <String, Object?>{};
      case ('token', 'password'):
        final account = emailAccounts['$address'];
        if (account == null || account.password != body['password']) {
          throw const FakePostgrestError('invalid_credentials', 'Invalid');
        }
        if (!account.isConfirmed) {
          throw const FakePostgrestError('email_not_confirmed', 'Unconfirmed');
        }
        return _open('$address');
      case ('token', 'pkce'):
        final asked = _authCodes.remove(body['auth_code']);
        if (asked == null) {
          throw const FakePostgrestError(
            'flow_state_not_found',
            'Unknown code',
            status: 404,
          );
        }
        final proof = base64Url
            .encode(
              sha256.convert(ascii.encode('${body['code_verifier']}')).bytes,
            )
            .replaceAll('=', '');
        if (proof != asked.challenge) {
          throw const FakePostgrestError('bad_code_verifier', 'Other phone');
        }
        return _open(asked.email);
      case ('user', _):
        if (!knowsSession) {
          throw const FakePostgrestError('no_session', '', status: 401);
        }
        final account = emailAccounts[email];
        final password = _acceptable(body['password']);
        if (account == null) {
          throw const FakePostgrestError('user_not_found', '', status: 404);
        }
        if (password == account.password) {
          throw const FakePostgrestError('same_password', 'Same', status: 422);
        }
        account.password = password;
        return FakeSupabase._userJson(
          user: user,
          email: email,
          provider: provider,
        );
      default:
        return FakeSupabase._unknown(name);
    }
  }

  String _acceptable(Object? password) {
    if (password is! String || password.length < _minLength) {
      throw const FakePostgrestError('weak_password', 'Too short', status: 422);
    }
    return password;
  }

  void _send(String kind, String to, Map<String, String> query, Row body) {
    final page = query['redirect_to'] ?? '';
    final challenge = body['code_challenge'];
    if (!_pages.hasMatch(page) || challenge is! String) {
      surprises.add('$kind: a link to "$page" with the proof $challenge');
      return;
    }
    final code = _id('code');
    _authCodes[code] = (email: to, challenge: challenge);
    mails.add(
      FakeMail(
        to: to,
        kind: kind,
        link: Uri.parse(page).replace(queryParameters: {'code': code}),
      ),
    );
  }

  /// Opens the session of the account of [address]; the first time, what the
  /// trigger of new users creates has the name typed with it.
  Object? _open(String address) {
    final account = emailAccounts[address]!;
    if (data.profiles.isEmpty) {
      data.welcomeCamille();
      data.profiles.single['display_name'] = account.name;
    }
    account.isConfirmed = true;
    knowsSession = true;
    provider = 'email';
    email = address;
    return _session;
  }
}
