import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zeni/app/router/routes.dart';
import 'package:zeni/core/l10n/l10n.dart';
import 'package:zeni/core/result/failure.dart';
import 'package:zeni/core/ui/page_margin.dart';
import 'package:zeni/core/ui/save_button.dart';
import 'package:zeni/core/ui/sections.dart';
import 'package:zeni/features/accounts/presentation/failure_snack_bar.dart';
import 'package:zeni/features/auth/domain/entities/auth_link.dart';
import 'package:zeni/features/auth/presentation/auth_providers.dart';
import 'package:zeni/features/auth/presentation/email_auth_controller.dart';
import 'package:zeni/features/auth/presentation/password_field.dart';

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
  final _form = GlobalKey<FormState>();
  final _password = TextEditingController();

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

  @override
  void dispose() {
    _password.dispose();
    super.dispose();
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

  Future<void> _save() async {
    if (!(_form.currentState?.validate() ?? false)) return;
    final l10n = context.l10n;
    final messenger = ScaffoldMessenger.of(context);
    final saved = await ref
        .read(emailAuthControllerProvider.notifier)
        .choosePassword(_password.text);
    if (!saved || !mounted) return;
    TextInput.finishAutofillContext();
    showMessageOn(messenger, l10n.passwordChanged);
    const HomeRoute().go(context);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final state = ref.watch(emailAuthControllerProvider);
    final refused = _refused;

    return Scaffold(
      appBar: AppBar(
        // Signed out, it leads to the sign-in page.
        leading: CloseButton(onPressed: () => const HomeRoute().go(context)),
        title: Text(_isOpen ? l10n.newPasswordTitle : l10n.appTitle),
      ),
      body: _isOpen
          ? Form(
              key: _form,
              child: AutofillGroup(
                child: ListView(
                  padding: const EdgeInsets.all(24).aboveNavigationBar(context),
                  children: [
                    if (ref.watch(currentEmailProvider) case final email?)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 16),
                        child: Text(
                          email,
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                      ),
                    Text(switch (widget.link) {
                      AuthLink.confirm => l10n.firstPasswordText,
                      AuthLink.reset => l10n.newPasswordText,
                    }),
                    const SizedBox(height: 16),
                    PasswordField(
                      controller: _password,
                      label: l10n.newPasswordTitle,
                      isNew: true,
                      onChanged: ref
                          .read(emailAuthControllerProvider.notifier)
                          .forgetFailure,
                      onSubmitted: () => unawaited(_save()),
                    ),
                    FormFailure(switch (state) {
                      AsyncError(:final Failure error) => error,
                      _ => null,
                    }),
                    SaveButton(onPressed: state.isLoading ? null : _save),
                  ],
                ),
              ),
            )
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
