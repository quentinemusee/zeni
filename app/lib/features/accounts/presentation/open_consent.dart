import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:zeni/core/l10n/l10n.dart';
import 'package:zeni/core/platform/android_app_settings.dart';
import 'package:zeni/core/result/failure.dart';
import 'package:zeni/features/accounts/domain/entities/institution.dart';
import 'package:zeni/features/accounts/presentation/accounts_controller.dart';

/// Opens the consent page of [institution] in the browser or the bank app;
/// the bank sends the user back through the return App Link.
///
/// When the bank's own app is installed and known to take over the consent
/// page, first explains how to stop it and offers to open its settings.
Future<void> openConsent(
  BuildContext context,
  AccountsController controller,
  Institution institution, {
  String? connectionId,
}) async {
  final package = institution.consentInterceptingApp;
  if (package != null) {
    final settings = ProviderScope.containerOf(
      context,
      listen: false,
    ).read(androidAppSettingsProvider);
    if (await settings.isInstalled(package)) {
      if (!context.mounted) return;
      final proceed = await showDialog<bool>(
        context: context,
        builder: (_) => BankAppHintDialog(
          bank: institution.name,
          onOpenSettings: () => settings.openOpenByDefault(package),
        ),
      );
      if (proceed != true) return;
    }
  }
  final url = await controller.startLink(
    institution,
    connectionId: connectionId,
  );
  if (url == null) return;
  final opened = await launchUrl(url, mode: LaunchMode.externalApplication);
  if (!opened) controller.fail(const UnexpectedFailure('launchUrl failed'));
}

/// Explains that the [bank] app may take over the consent page; pops `true`
/// to go on. It stays open while the user visits the settings.
class BankAppHintDialog extends StatelessWidget {
  /// Creates the dialog.
  const new({required this.bank, required this.onOpenSettings, super.key});

  /// The bank name.
  final String bank;

  /// Opens the "Open by default" settings of the bank app.
  final VoidCallback onOpenSettings;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return AlertDialog(
      title: Text(l10n.bankAppHintTitle(bank)),
      content: Text(l10n.bankAppHintBody(bank)),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: Text(l10n.cancel),
        ),
        TextButton(
          onPressed: onOpenSettings,
          child: Text(l10n.bankAppHintOpenSettings),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(true),
          child: Text(l10n.bankAppHintContinue),
        ),
      ],
    );
  }
}
