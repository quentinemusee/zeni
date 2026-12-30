import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zeni/app/router/routes.dart';
import 'package:zeni/core/l10n/l10n.dart';
import 'package:zeni/core/result/failure.dart';
import 'package:zeni/core/ui/brand_layout.dart';
import 'package:zeni/features/auth/presentation/auth_providers.dart';
import 'package:zeni/features/auth/presentation/sign_in_controller.dart';

class SignInPage extends ConsumerWidget {
  const new({this.from, super.key});

  /// The link that opened the app, to follow once signed in.
  final String? from;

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
      body: BrandLayout(
        text: l10n.signInTagline,
        actions: [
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
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: state.isLoading
                ? null
                : () => EmailSignInRoute(from: from).go(context),
            icon: const Icon(Icons.mail_outline),
            label: Text(l10n.signInWithEmail),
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
    );
  }
}
