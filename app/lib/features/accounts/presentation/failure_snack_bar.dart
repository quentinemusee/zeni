import 'package:material_ui/material_ui.dart';
import 'package:zeni/core/l10n/l10n.dart';
import 'package:zeni/core/result/failure.dart';

/// Shows [failure] as a snack bar.
void showFailure(BuildContext context, Failure failure) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(content: Text(context.l10n.failureMessage(failure))),
    );
}

/// Shows a short [message] as a snack bar.
void showMessage(BuildContext context, String message) =>
    showMessageOn(ScaffoldMessenger.of(context), message);

/// Shows a short [message] on [messenger], for a widget that may be gone when
/// there is something to tell. With an [action], usually the way back, it
/// stays longer.
void showMessageOn(
  ScaffoldMessengerState messenger,
  String message, {
  String? action,
  VoidCallback? onAction,
}) => messenger
  ..hideCurrentSnackBar()
  ..showSnackBar(
    SnackBar(
      content: Text(message),
      duration: Duration(seconds: action == null ? 4 : 10),
      persist: false,
      action: action == null || onAction == null
          ? null
          : SnackBarAction(label: action, onPressed: onAction),
    ),
  );
