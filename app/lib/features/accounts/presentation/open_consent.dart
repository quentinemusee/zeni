import 'package:material_ui/material_ui.dart';
import 'package:zeni/app/router/routes.dart';
import 'package:zeni/core/l10n/l10n.dart';
import 'package:zeni/features/accounts/domain/entities/institution.dart';
import 'package:zeni/features/accounts/presentation/accounts_controller.dart';

/// Asks where to approve the access (bank app or browser), starts the
/// consent of [institution] and opens it in [ConsentRoute]; the bank sends
/// the user back through the return App Link.
Future<void> openConsent(
  BuildContext context,
  AccountsController controller,
  Institution institution, {
  String? connectionId,
}) async {
  final inBrowser = await showDialog<bool>(
    context: context,
    builder: (_) => const ConsentChoiceDialog(),
  );
  if (inBrowser == null) return;
  final url = await controller.startLink(
    institution,
    connectionId: connectionId,
  );
  if (url == null || !context.mounted) return;
  await ConsentRoute(
    url: url.toString(),
    inBrowser: inBrowser,
  ).push<void>(context);
}

/// Where to approve the bank access: pops `false` for the bank app, `true`
/// for the browser.
class ConsentChoiceDialog extends StatelessWidget {
  /// Creates the dialog.
  const new({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return AlertDialog(
      title: Text(l10n.consentChoiceTitle),
      content: Text(l10n.consentChoiceBody),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.cancel),
        ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(true),
          child: Text(l10n.consentChoiceBrowser),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: Text(l10n.consentChoiceBankApp),
        ),
      ],
    );
  }
}
