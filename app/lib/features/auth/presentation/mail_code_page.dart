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
import 'package:zeni/features/auth/domain/entities/credentials.dart';
import 'package:zeni/features/auth/presentation/auth_providers.dart';
import 'package:zeni/features/auth/presentation/email_auth_controller.dart';
import 'package:zeni/features/auth/presentation/new_password_form.dart';
import 'package:zeni/features/auth/presentation/password_field.dart';

/// Where the user waits for a mail: they open its link on this phone, or type
/// here its code, read on whichever device. The code opens the session, then
/// the page asks for the password of the account.
class MailCodePage extends ConsumerStatefulWidget {
  /// Creates the page.
  const new({super.key});

  @override
  ConsumerState<MailCodePage> createState() => _MailCodePageState();
}

class _MailCodePageState extends ConsumerState<MailCodePage> {
  final _form = GlobalKey<FormState>();
  final _code = TextEditingController();

  /// What the mail whose code opened the session was for; `null` until then.
  AuthLink? _opened;

  EmailAuthController get _controller =>
      ref.read(emailAuthControllerProvider.notifier);

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  Future<void> _open(AwaitedMail mail) async {
    if (!(_form.currentState?.validate() ?? false)) return;
    final opened = await _controller.openCode(
      email: mail.email,
      code: _code.text,
      link: mail.link,
    );
    if (!opened || !mounted) return;
    setState(() => _opened = mail.link);
    ref.read(mailAwaitedProvider.notifier).forget();
  }

  /// Sends a mail whose code works whether the address is confirmed or not:
  /// the link of the first one may have been opened elsewhere.
  Future<void> _sendAgain(AwaitedMail mail) async {
    final l10n = context.l10n;
    final messenger = ScaffoldMessenger.of(context);
    if (!await _controller.askReset(mail.email)) return;
    ref.read(mailAwaitedProvider.notifier).expect(mail.email, AuthLink.reset);
    showMessageOn(messenger, l10n.inboxSentAgain);
  }

  void _leave() {
    _controller.forgetFailure();
    ref.read(mailAwaitedProvider.notifier).forget();
    // Signed out, the home leads to the sign-in page.
    if (_opened == null) {
      const EmailSignInRoute().go(context);
    } else {
      const HomeRoute().go(context);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final opened = _opened;
    final mail = ref.watch(mailAwaitedProvider);
    final state = ref.watch(emailAuthControllerProvider);
    final busy = state.isLoading;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _leave();
      },
      child: Scaffold(
        appBar: AppBar(
          leading: CloseButton(onPressed: _leave),
          title: Text(opened == null ? l10n.inboxTitle : l10n.newPasswordTitle),
        ),
        body: switch ((opened, mail)) {
          (final link?, _) => NewPasswordForm(link: link),
          // Nothing is awaited: the app was closed since.
          (null, null) => Center(
            child: EmptyState(
              icon: Icons.mark_email_unread_outlined,
              title: l10n.mailCodeNothing,
              action: l10n.inboxBack,
              onAction: _leave,
            ),
          ),
          (null, final mail?) => Form(
            key: _form,
            child: ListView(
              padding: const EdgeInsets.all(24).aboveNavigationBar(context),
              children: [
                EmptyState(
                  icon: Icons.mark_email_unread_outlined,
                  title: switch (mail.link) {
                    AuthLink.confirm => l10n.inboxConfirmText(mail.email),
                    AuthLink.reset => l10n.forgotSentText(mail.email),
                  },
                  text: l10n.inboxHelp,
                ),
                const SizedBox(height: 8),
                TextFormField(
                  controller: _code,
                  keyboardType: TextInputType.number,
                  textInputAction: TextInputAction.done,
                  autofillHints: const [AutofillHints.oneTimeCode],
                  inputFormatters: [
                    FilteringTextInputFormatter.allow(RegExp(r'[\d\s]')),
                    LengthLimitingTextInputFormatter(16),
                  ],
                  onChanged: (_) => _controller.forgetFailure(),
                  onFieldSubmitted: (_) => unawaited(_open(mail)),
                  decoration: InputDecoration(labelText: l10n.mailCodeLabel),
                  validator: (value) => MailCode.accepts(value ?? '')
                      ? null
                      : l10n.mailCodeMissing,
                ),
                FormFailure(switch (state) {
                  AsyncError(:final Failure error) => error,
                  _ => null,
                }),
                SaveButton(
                  label: l10n.authLinkContinue,
                  busyLabel: l10n.working,
                  onPressed: busy ? null : () => _open(mail),
                ),
                const SizedBox(height: 8),
                FilledButton.tonal(
                  onPressed: busy ? null : () => unawaited(_sendAgain(mail)),
                  child: Text(l10n.inboxSendAgain),
                ),
                const SizedBox(height: 8),
                TextButton(onPressed: _leave, child: Text(l10n.inboxBack)),
              ],
            ),
          ),
        },
      ),
    );
  }
}
