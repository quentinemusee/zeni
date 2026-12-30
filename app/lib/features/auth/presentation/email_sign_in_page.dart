import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zeni/core/l10n/l10n.dart';
import 'package:zeni/core/result/failure.dart';
import 'package:zeni/core/ui/page_margin.dart';
import 'package:zeni/core/ui/save_button.dart';
import 'package:zeni/core/ui/sections.dart';
import 'package:zeni/features/accounts/presentation/failure_snack_bar.dart';
import 'package:zeni/features/auth/domain/usecases/change_name.dart';
import 'package:zeni/features/auth/presentation/email_auth_controller.dart';
import 'package:zeni/features/auth/presentation/password_field.dart';

/// What the page asks for now.
enum _Step {
  /// The address and the password of an account.
  signIn,

  /// What a new account needs.
  create,

  /// The address of an account whose password is lost.
  forgot,

  /// Nothing more: the link that confirms the address is in a mail.
  confirmSent,

  /// Nothing more: the link to a new password is in a mail, if any.
  resetSent,
}

/// Signs in with an address and a password, creates such an account, or asks
/// for a new password.
class EmailSignInPage extends ConsumerStatefulWidget {
  /// Creates the page.
  const new({super.key});

  @override
  ConsumerState<EmailSignInPage> createState() => _EmailSignInPageState();
}

class _EmailSignInPageState extends ConsumerState<EmailSignInPage> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _email = TextEditingController();
  final _password = TextEditingController();
  _Step _step = _Step.signIn;

  EmailAuthController get _controller =>
      ref.read(emailAuthControllerProvider.notifier);

  @override
  void dispose() {
    _name.dispose();
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  void _show(_Step step) {
    _controller.forgetFailure();
    // The password of an account is not the start of another one's.
    if (step != _Step.signIn) _password.clear();
    setState(() => _step = step);
  }

  bool get _isValid => _form.currentState?.validate() ?? false;

  Future<void> _signIn() async {
    if (!_isValid) return;
    final signedIn = await _controller.signIn(
      email: _email.text,
      password: _password.text,
    );
    if (signedIn) {
      // The password manager of the phone may keep them; the app leaves this
      // page by itself.
      TextInput.finishAutofillContext();
      return;
    }
    if (!mounted) return;
    final failure = ref.read(emailAuthControllerProvider).error;
    // The link may be lost: this is where another one is asked for.
    if (failure is EmailNotConfirmedFailure) _show(_Step.confirmSent);
  }

  Future<void> _create() async {
    if (!_isValid) return;
    final created = await _controller.createAccount(
      email: _email.text,
      password: _password.text,
      name: _name.text,
    );
    if (!created || !mounted) return;
    TextInput.finishAutofillContext();
    _show(_Step.confirmSent);
  }

  Future<void> _askReset() async {
    if (!_isValid) return;
    final asked = await _controller.askReset(_email.text);
    if (asked && mounted) _show(_Step.resetSent);
  }

  Future<void> _sendAgain() async {
    final l10n = context.l10n;
    final messenger = ScaffoldMessenger.of(context);
    if (await _controller.sendAgain(_email.text)) {
      showMessageOn(messenger, l10n.inboxSentAgain);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final state = ref.watch(emailAuthControllerProvider);
    final busy = state.isLoading;
    final failure = switch (state) {
      AsyncError(:final Failure error) => error,
      _ => null,
    };
    final forget = _controller.forgetFailure;
    final email = _email.text.trim();

    return PopScope(
      // Back leads to the sign-in form first.
      canPop: _step == _Step.signIn,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _show(_Step.signIn);
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(switch (_step) {
            _Step.signIn => l10n.emailSignInTitle,
            _Step.create => l10n.emailCreate,
            _Step.forgot || _Step.resetSent => l10n.emailForgot,
            _Step.confirmSent => l10n.inboxTitle,
          }),
        ),
        body: Form(
          key: _form,
          child: AutofillGroup(
            child: ListView(
              // Each step has its own fields, and what they complained of.
              key: ValueKey(_step),
              padding: const EdgeInsets.all(24).aboveNavigationBar(context),
              children: switch (_step) {
                _Step.signIn => [
                  EmailField(controller: _email, onChanged: forget),
                  const SizedBox(height: 16),
                  PasswordField(
                    controller: _password,
                    label: l10n.passwordLabel,
                    onChanged: forget,
                    onSubmitted: () => unawaited(_signIn()),
                  ),
                  FormFailure(failure),
                  SaveButton(
                    label: l10n.emailSignInTitle,
                    busyLabel: l10n.working,
                    onPressed: busy ? null : _signIn,
                  ),
                  const SizedBox(height: 8),
                  TextButton(
                    onPressed: busy ? null : () => _show(_Step.forgot),
                    child: Text(l10n.emailForgot),
                  ),
                  TextButton(
                    onPressed: busy ? null : () => _show(_Step.create),
                    child: Text(l10n.emailCreate),
                  ),
                ],
                _Step.create => [
                  TextFormField(
                    controller: _name,
                    textCapitalization: TextCapitalization.words,
                    textInputAction: TextInputAction.next,
                    autofillHints: const [AutofillHints.name],
                    maxLength: ChangeName.maxLength,
                    onChanged: (_) => forget(),
                    decoration: InputDecoration(
                      labelText: l10n.createAccountName,
                      helperText: l10n.settingsNameHint,
                    ),
                    validator: (value) => (value ?? '').trim().isEmpty
                        ? l10n.createAccountNameMissing
                        : null,
                  ),
                  const SizedBox(height: 16),
                  EmailField(controller: _email, onChanged: forget),
                  const SizedBox(height: 16),
                  PasswordField(
                    controller: _password,
                    label: l10n.passwordLabel,
                    isNew: true,
                    onChanged: forget,
                    onSubmitted: () => unawaited(_create()),
                  ),
                  FormFailure(failure),
                  SaveButton(
                    label: l10n.createAccountButton,
                    busyLabel: l10n.working,
                    onPressed: busy ? null : _create,
                  ),
                ],
                _Step.forgot => [
                  Text(l10n.forgotText),
                  const SizedBox(height: 16),
                  EmailField(controller: _email, onChanged: forget),
                  FormFailure(failure),
                  SaveButton(
                    label: l10n.forgotButton,
                    busyLabel: l10n.working,
                    onPressed: busy ? null : _askReset,
                  ),
                ],
                _Step.confirmSent => [
                  EmptyState(
                    icon: Icons.mark_email_unread_outlined,
                    title: l10n.inboxConfirmText(email),
                    text: l10n.inboxHelp,
                  ),
                  FormFailure(
                    // Told by the mail itself.
                    failure is EmailNotConfirmedFailure ? null : failure,
                  ),
                  FilledButton.tonal(
                    onPressed: busy ? null : () => unawaited(_sendAgain()),
                    child: Text(l10n.inboxSendAgain),
                  ),
                  const SizedBox(height: 8),
                  TextButton(
                    onPressed: () => _show(_Step.signIn),
                    child: Text(l10n.inboxBack),
                  ),
                ],
                _Step.resetSent => [
                  EmptyState(
                    icon: Icons.mark_email_unread_outlined,
                    title: l10n.inboxTitle,
                    text: l10n.forgotSentText(email),
                  ),
                  const SizedBox(height: 24),
                  FilledButton.tonal(
                    onPressed: () => _show(_Step.signIn),
                    child: Text(l10n.inboxBack),
                  ),
                ],
              },
            ),
          ),
        ),
      ),
    );
  }
}
