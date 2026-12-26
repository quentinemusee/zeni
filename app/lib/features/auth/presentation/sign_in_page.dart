import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zeni/core/l10n/l10n.dart';
import 'package:zeni/core/result/failure.dart';
import 'package:zeni/core/ui/brush_ring.dart';
import 'package:zeni/features/auth/presentation/auth_providers.dart';
import 'package:zeni/features/auth/presentation/sign_in_controller.dart';

class SignInPage extends ConsumerWidget {
  const new({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final state = ref.watch(signInControllerProvider);
    final controller = ref.read(signInControllerProvider.notifier);

    ref.listen(signInControllerProvider, (_, next) {
      if (next case AsyncError(:final Failure error)) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(content: Text(l10n.failureMessage(error))));
      }
    });

    return Scaffold(
      body: SafeArea(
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
                            l10n.appTitle,
                            style: theme.textTheme.displayMedium?.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        const SizedBox(height: 32),
                        Text(
                          l10n.signInTagline,
                          style: theme.textTheme.titleLarge,
                          textAlign: TextAlign.center,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              if (ref.watch(sessionLostProvider).value ?? false)
                Padding(
                  padding: const EdgeInsets.only(top: 16),
                  child: Text(
                    l10n.failureUnauthorized,
                    style: theme.textTheme.bodyMedium,
                    textAlign: TextAlign.center,
                  ),
                ),
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: state.isLoading ? null : controller.signIn,
                icon: state.isLoading
                    ? const SizedBox.square(
                        dimension: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.login),
                label: Text(l10n.signInWithGoogle),
              ),
              const SizedBox(height: 12),
              Text(
                l10n.signInReadOnly,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
