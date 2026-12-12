import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zeni/app/router/routes.dart';
import 'package:zeni/core/l10n/l10n.dart';
import 'package:zeni/core/result/failure.dart';
import 'package:zeni/core/result/result.dart';
import 'package:zeni/features/accounts/presentation/accounts_providers.dart';
import 'package:zeni/features/accounts/presentation/failure_snack_bar.dart';

/// Opened by the App Link the bank returns to: completes the consent.
class BankReturnPage extends ConsumerStatefulWidget {
  const new({this.code, this.state, this.error, super.key});

  /// The authorization code, on success.
  final String? code;

  /// The `state` sent with the consent request.
  final String? state;

  /// The error code, when the consent failed or was refused.
  final String? error;

  @override
  ConsumerState<BankReturnPage> createState() => _BankReturnPageState();
}

class _BankReturnPageState extends ConsumerState<BankReturnPage> {
  Failure? _failure;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _complete());
  }

  Future<void> _complete() async {
    final result = await ref.read(completeBankLinkProvider)(
      code: widget.code,
      state: widget.state,
      error: widget.error,
    );
    if (!mounted) return;
    switch (result) {
      case Ok():
        showMessage(context, context.l10n.bankLinked);
        const AccountsRoute().go(context);
      case Err(:final failure):
        setState(() => _failure = failure);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final failure = _failure;
    return Scaffold(
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (failure == null) ...[
                const CircularProgressIndicator(),
                const SizedBox(height: 24),
                Text(l10n.bankReturnLinking, textAlign: TextAlign.center),
              ] else ...[
                Icon(
                  Icons.error_outline,
                  size: 48,
                  color: Theme.of(context).colorScheme.error,
                ),
                const SizedBox(height: 16),
                Text(l10n.failureMessage(failure), textAlign: TextAlign.center),
                const SizedBox(height: 24),
                FilledButton(
                  onPressed: () => const AccountsRoute().go(context),
                  child: Text(l10n.backToAccounts),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
