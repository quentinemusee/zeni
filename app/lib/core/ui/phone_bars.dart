import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// Leaves nothing of the bars of the phone but their icons, above [child] that
/// goes on behind them.
class PhoneBars extends StatelessWidget {
  /// Creates the bars around [child].
  const new({required this.child, this.behindButtons, super.key});

  /// What shows behind the bars.
  final Widget child;

  /// The only colour behind the buttons at the bottom of the phone; null when
  /// a page scrolls there: Android then dims it for them.
  final Color? behindButtons;

  @override
  Widget build(BuildContext context) {
    final page = Theme.of(context).brightness;
    final buttons = switch (behindButtons) {
      final color? => ThemeData.estimateBrightnessForColor(color),
      null => page,
    };
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: page.opposite,
        systemNavigationBarColor: Colors.transparent,
        systemNavigationBarIconBrightness: buttons.opposite,
        systemNavigationBarContrastEnforced: behindButtons == null,
      ),
      child: child,
    );
  }
}

extension on Brightness {
  /// What can be read above it.
  Brightness get opposite => switch (this) {
    Brightness.light => Brightness.dark,
    Brightness.dark => Brightness.light,
  };
}
