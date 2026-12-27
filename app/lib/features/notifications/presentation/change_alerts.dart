import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zeni/core/ui/read_only.dart';
import 'package:zeni/features/notifications/domain/entities/alert_settings.dart';
import 'package:zeni/features/notifications/presentation/notifications_controller.dart';

/// Changes what the user wants to be told, unless nothing can be changed for
/// now.
void changeAlerts(
  BuildContext context,
  WidgetRef ref,
  AlertSettings Function(AlertSettings settings) change,
) {
  if (ReadOnly.refuses(context)) return;
  unawaited(ref.read(notificationsControllerProvider.notifier).change(change));
}
