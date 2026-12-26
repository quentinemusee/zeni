import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zeni/app/shell/action_failures.dart';
import 'package:zeni/core/l10n/l10n.dart';
import 'package:zeni/features/shared_expenses/domain/repositories/shared_expenses_repository.dart';
import 'package:zeni/features/sharing/domain/repositories/sharing_repository.dart';

import 'fakes.dart';

extension PumpApp on WidgetTester {
  /// Pumps [widget] inside a localized MaterialApp and a ProviderScope,
  /// with sharing served by [sharing] (empty by default). As in the app, the
  /// actions that fail tell why.
  Future<void> pumpApp(
    Widget widget, {
    List<Override> overrides = const [],
    Locale locale = const Locale('en'),
    SharingRepository? sharing,
    SharedExpensesRepository? sharedExpenses,
  }) => pumpWidget(
    ProviderScope(
      overrides: [...sharingOverrides(sharing, sharedExpenses), ...overrides],
      child: MaterialApp(
        locale: locale,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: ActionFailures(child: widget),
      ),
    ),
  );
}
