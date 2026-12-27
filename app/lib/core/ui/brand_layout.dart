import 'package:material_ui/material_ui.dart';
import 'package:zeni/core/l10n/l10n.dart';
import 'package:zeni/core/ui/brush_ring.dart';
import 'package:zeni/core/ui/phone_bars.dart';

/// What stands before the pages of the app: its name in its ring above
/// [text], and the [actions] at the bottom.
class BrandLayout extends StatelessWidget {
  /// Creates the layout.
  const new({required this.text, required this.actions, super.key});

  /// What to know here.
  final String text;

  /// What to do here, as wide as the screen.
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final texts = Theme.of(context).textTheme;
    return PhoneBars(
      behindButtons: Theme.of(context).colorScheme.surface,
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: Center(
                  child: SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        BrushRing(
                          size: 232,
                          child: Text(
                            context.l10n.appTitle,
                            style: texts.displayMedium?.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        const SizedBox(height: 32),
                        Text(
                          text,
                          style: texts.titleLarge,
                          textAlign: TextAlign.center,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              ...actions,
            ],
          ),
        ),
      ),
    );
  }
}
