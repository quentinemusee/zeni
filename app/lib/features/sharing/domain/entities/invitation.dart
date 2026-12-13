import 'package:meta/meta.dart';

/// What an invitation leads to.
@immutable
final class InvitationPreview {
  /// Creates a preview.
  const new({
    required this.spaceId,
    required this.spaceName,
    required this.memberCount,
    required this.isMember,
    this.invitedBy,
  });

  /// The space the invitation leads to.
  final String spaceId;

  /// Its name.
  final String spaceName;

  /// Who invited, if still known.
  final String? invitedBy;

  /// How many members it has.
  final int memberCount;

  /// Whether the user is already a member.
  final bool isMember;
}

/// The address of the invitation pages and App Links.
const invitationHost = 'zeni-83bc3.web.app';

/// The path of the invitation App Link of a flavor.
String invitationPath({required bool dev}) => dev ? '/dev/invite' : '/invite';

/// The link that invites with [token].
Uri invitationLink(String token, {required bool dev}) =>
    Uri.https(invitationHost, invitationPath(dev: dev), {'t': token});

/// The token of an invitation link, or of the bare token, in [text]; null
/// when there is none.
String? invitationToken(String text) {
  final token = RegExp(r'(?:[?&]t=)?([0-9a-f]{64})\b').firstMatch(text.trim());
  return token?.group(1);
}
