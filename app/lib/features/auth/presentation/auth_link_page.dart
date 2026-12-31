import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zeni/app/router/routes.dart';
import 'package:zeni/core/l10n/l10n.dart';
import 'package:zeni/core/result/failure.dart';
import 'package:zeni/core/ui/page_margin.dart';
import 'package:zeni/core/ui/sections.dart';
import 'package:zeni/features/auth/domain/entities/auth_link.dart';
import 'package:zeni/features/auth/presentation/email_auth_controller.dart';
import 'package:zeni/features/auth/presentation/new_password_form.dart';

/// Where the link of a mail arrives: it opens the session it stands for, asks
/// for the password of the account, then opens the app.
class AuthLinkPage extends ConsumerStatefulWidget {
  /// Creates the page.
  const new({required this.link, required this.code, super.key});

  /// What the link is for.
  final AuthLink link;

  /// What the server gave for the session; `null` when it refused the link.
  final String? code;

  @override
  ConsumerState<AuthLinkPage> createState() => _AuthLinkPageState();
}

class _AuthLinkPageState extends ConsumerState<AuthLinkPage> {
  /// Whether this page opened the session of its link: only then may a
  /// password be chosen without the current one.
  bool _isOpen = false;

  /// Why the link opened nothing.
  Failure? _refused;

  @override
  void initState() {
    super.initState();
    // Providers do not change while the page is built.
    unawaited(Future.microtask(_open));
  }

  Future<void> _open() async {
    setState(() => _refused = null);
    final controller = ref.read(emailAuthControllerProvider.notifier);
    final opened = await controller.openLink(widget.code);
    if (!mounted) return;
    if (!opened) {
      final failure = ref.read(emailAuthControllerProvider).error;
      setState(
        () => _refused = failure is Failure
            ? failure
            : const LinkExpiredFailure(),
      );
      controller.forgetFailure();
    } else {
      setState(() => _isOpen = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    // Kept while the page lives: it carries what opening the link gave.
    ref.watch(emailAuthControllerProvider);
    final refused = _refused;

    return Scaffold(
      appBar: AppBar(
        // Signed out, it leads to the sign-in page.
        leading: CloseButton(onPressed: () => const HomeRoute().go(context)),
        title: Text(_isOpen ? l10n.newPasswordTitle : l10n.appTitle),
      ),
      body: _isOpen
          ? NewPasswordForm(link: widget.link)
          : Center(
              child: SingleChildScrollView(
                padding: EdgeInsets.zero.aboveNavigationBar(context),
                child: switch (refused) {
                  null => Column(
                    mainAxisSize: MainAxisSize.min,
                    spacing: 24,
                    children: [
                      const CircularProgressIndicator(),
                      Text(l10n.authLinkConfirming),
                    ],
                  ),
                  // The link was not tried: it is still good.
                  NetworkFailure() ||
                  TooManyAttemptsFailure() ||
                  UnexpectedFailure() => EmptyState(
                    icon: refused is NetworkFailure
                        ? Icons.cloud_off
                        : Icons.error_outline,
                    title: l10n.failureMessage(refused),
                    action: l10n.retry,
                    onAction: () => unawaited(_open()),
                  ),
                  AlreadySignedInFailure() => EmptyState(
                    icon: Icons.person_outline,
                    title: l10n.failureAlreadySignedIn,
                    text: l10n.alreadySignedInHelp,
                    action: l10n.authLinkContinue,
                    onAction: () => const HomeRoute().go(context),
                  ),
                  _ => EmptyState(
                    icon: Icons.link_off,
                    title: l10n.failureLinkExpired,
                    text: l10n.linkExpiredHelp,
                    action: l10n.authLinkContinue,
                    onAction: () => const HomeRoute().go(context),
                  ),
                },
              ),
            ),
    );
  }
}
