import 'package:material_ui/material_ui.dart';
import 'package:zeni/app/router/routes.dart';
import 'package:zeni/features/accounts/domain/entities/institution.dart';
import 'package:zeni/features/accounts/presentation/accounts_controller.dart';

/// Starts the consent of [institution] and opens it in [ConsentRoute]; the
/// bank sends the user back through the return App Link.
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
  if (url == null || !context.mounted) return;
  await ConsentRoute(url: url.toString()).push<void>(context);
}
