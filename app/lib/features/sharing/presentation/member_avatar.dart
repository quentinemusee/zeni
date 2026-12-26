import 'package:material_ui/material_ui.dart';
import 'package:zeni/features/sharing/domain/entities/space_member.dart';

/// The picture of a member, or the first letter of their name.
class MemberAvatar extends StatelessWidget {
  /// Creates the avatar.
  const new({required this.name, this.avatarUrl, this.radius = 20, super.key});

  /// The avatar of [member].
  new of(SpaceMember member, {this.radius = 20, super.key})
    : name = member.displayName,
      avatarUrl = member.avatarUrl;

  /// The name of the member.
  final String name;

  /// Their picture, if any.
  final String? avatarUrl;

  /// The size of the avatar.
  final double radius;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: CircleAvatar(
      radius: radius,
      foregroundImage: avatarUrl == null ? null : NetworkImage(avatarUrl!),
      child: Text(
        name.characters.take(1).string.toUpperCase(),
        style: TextStyle(fontSize: radius * 0.8),
      ),
    ),
  );
}

/// The avatars of the first [members], each half over the previous one.
class MemberAvatars extends StatelessWidget {
  /// Creates the row.
  const new({required this.members, super.key});

  /// The members of a group.
  final List<SpaceMember> members;

  static const _shown = 3;
  static const _size = 40.0;
  static const _step = 26.0;

  @override
  Widget build(BuildContext context) {
    final shown = members.take(_shown).toList();
    if (shown.isEmpty) return const SizedBox.shrink();
    return SizedBox(
      width: _size + _step * (shown.length - 1),
      height: _size,
      child: Stack(
        children: [
          for (final (index, member) in shown.indexed)
            PositionedDirectional(
              start: _step * index,
              // The ring that sets it apart from the previous one.
              child: CircleAvatar(
                radius: _size / 2,
                backgroundColor: Theme.of(context).colorScheme.surface,
                child: MemberAvatar.of(member, radius: _size / 2 - 2),
              ),
            ),
        ],
      ),
    );
  }
}
