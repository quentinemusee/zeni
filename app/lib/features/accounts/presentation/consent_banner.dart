import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zeni/core/l10n/l10n.dart';
import 'package:zeni/core/ui/action_tile.dart';
import 'package:zeni/core/ui/read_only.dart';
import 'package:zeni/features/accounts/domain/entities/bank_connection.dart';
import 'package:zeni/features/accounts/domain/entities/institution.dart';
import 'package:zeni/features/accounts/presentation/accounts_controller.dart';
import 'package:zeni/features/accounts/presentation/accounts_providers.dart';
import 'package:zeni/features/accounts/presentation/open_consent.dart';

/// Links the bank of [connection] again.
Future<void> renewConsent(
  BuildContext context,
  WidgetRef ref,
  BankConnection connection,
) async {
  if (ReadOnly.refuses(context)) return;
  await openConsent(
    context,
    ref.read(accountsControllerProvider.notifier),
    Institution(
      name: connection.institutionName,
      country: connection.institutionCountry,
    ),
    connectionId: connection.id,
  );
}

/// What there is to know about the end of the link with a bank.
String consentText(
  BuildContext context,
  BankConnection connection,
  DateTime now,
) => connection.consentState(now) == ConsentState.expired
    ? context.l10n.consentExpired(connection.institutionName)
    : context.l10n.consentExpiringSoon(
        connection.institutionName,
        connection.daysLeft(now),
      );

/// A bank whose link ends soon, or has ended, with the way to renew it.
class ConsentBanner extends ConsumerWidget {
  /// Creates the banner.
  const new({required this.connection, super.key});

  /// The link with the bank.
  final BankConnection connection;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final now = ref.watch(clockProvider);
    final expired = connection.consentState(now) == ConsentState.expired;
    final color = expired
        ? scheme.onErrorContainer
        : scheme.onSecondaryContainer;
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      color: expired ? scheme.errorContainer : scheme.secondaryContainer,
      child: ActionTile(
        contentPadding: const EdgeInsets.fromLTRB(16, 4, 8, 4),
        leading: Icon(Icons.link_off, color: color),
        title: Text(
          consentText(context, connection, now),
          style: theme.textTheme.bodyMedium?.copyWith(color: color),
        ),
        trailing: TextButton(
          style: TextButton.styleFrom(foregroundColor: color),
          onPressed: () => unawaited(renewConsent(context, ref, connection)),
          child: Text(context.l10n.reconnect),
        ),
      ),
    );
  }
}
