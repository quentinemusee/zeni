import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:zeni/core/result/failure.dart';
import 'package:zeni/features/accounts/domain/entities/institution.dart';
import 'package:zeni/features/accounts/presentation/accounts_controller.dart';

/// Opens the consent page of [institution] in the browser or the bank app;
/// the bank sends the user back through the return App Link.
Future<void> openConsent(
  BuildContext context,
  AccountsController controller,
  Institution institution, {
  String? connectionId,
}) async {
  final url = await controller.startLink(
    institution,
    connectionId: connectionId,
  );
  if (url == null) return;
  final opened = await launchUrl(url, mode: LaunchMode.externalApplication);
  if (!opened) controller.fail(const UnexpectedFailure('launchUrl failed'));
}
