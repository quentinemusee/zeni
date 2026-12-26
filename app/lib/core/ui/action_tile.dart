import 'package:material_ui/material_ui.dart';

/// A list tile that ends with an action or an amount.
///
/// Where little text fits across the screen, with large letters above all,
/// what ends the tile goes under its text: beside it, it would leave room for
/// one word per line.
class ActionTile extends StatelessWidget {
  /// Creates the tile.
  const new({
    required this.title,
    this.leading,
    this.subtitle,
    this.trailing,
    this.contentPadding,
    this.onTap,
    super.key,
  });

  /// What the tile is about.
  final Widget title;

  /// An icon or an avatar before the text.
  final Widget? leading;

  /// More about it.
  final Widget? subtitle;

  /// The action or the amount.
  final Widget? trailing;

  /// The space around the content.
  final EdgeInsetsGeometry? contentPadding;

  /// Opens what the tile is about.
  final VoidCallback? onTap;

  /// The width below which the end goes under the text, for letters of the
  /// normal size.
  static const _roomy = 320.0;

  @override
  Widget build(BuildContext context) {
    final letters = MediaQuery.textScalerOf(context).scale(16) / 16;
    final under =
        trailing != null && MediaQuery.sizeOf(context).width / letters < _roomy;
    return ListTile(
      contentPadding: contentPadding,
      leading: leading,
      title: title,
      subtitle: under
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                ?subtitle,
                Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: trailing,
                ),
              ],
            )
          : subtitle,
      trailing: under ? null : trailing,
      onTap: onTap,
    );
  }
}
