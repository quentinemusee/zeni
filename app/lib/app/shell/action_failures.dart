import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zeni/core/result/failure.dart';
import 'package:zeni/features/accounts/presentation/accounts_controller.dart';
import 'package:zeni/features/accounts/presentation/failure_snack_bar.dart';
import 'package:zeni/features/budgets/presentation/budgets_controller.dart';
import 'package:zeni/features/notifications/presentation/notifications_controller.dart';
import 'package:zeni/features/provisions/presentation/provisions_controller.dart';
import 'package:zeni/features/settings/presentation/settings_controller.dart';
import 'package:zeni/features/shared_expenses/presentation/shared_expenses_controller.dart';
import 'package:zeni/features/sharing/presentation/sharing_controller.dart';
import 'package:zeni/features/transactions/presentation/transactions_controller.dart';

/// Calls [onState] each time an action of the user starts, ends or fails.
/// To call from `build`, as `ref.listen`.
void listenToActions(
  WidgetRef ref,
  void Function(AsyncValue<void> state) onState,
) {
  for (final controller in [
    accountsControllerProvider,
    transactionsControllerProvider,
    budgetsControllerProvider,
    provisionsControllerProvider,
    notificationsControllerProvider,
    sharingControllerProvider,
    sharedExpensesControllerProvider,
    settingsControllerProvider,
  ]) {
    ref.listen(controller, (_, state) => onState(state));
  }
}

/// Tells why an action failed, whichever page started it, and keeps the
/// actions alive once that page is gone. An open sheet tells it itself.
class ActionFailures extends ConsumerWidget {
  /// Creates the listener above [child].
  const new({required this.child, super.key});

  /// The pages that start actions.
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    listenToActions(ref, (state) {
      if (state case AsyncError(error: final Failure failure)) {
        // Behind the sheet, it would outlive another try that works.
        if (!_isSheetOpen(context)) showFailure(context, failure);
      }
    });
    return child;
  }

  static bool _isSheetOpen(BuildContext context) {
    var isOpen = false;
    // Only looks at the route on top: nothing is popped.
    Navigator.of(context, rootNavigator: true).popUntil((route) {
      isOpen = route is ModalBottomSheetRoute;
      return true;
    });
    return isOpen;
  }
}
