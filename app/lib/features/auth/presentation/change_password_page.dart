import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zeni/core/l10n/l10n.dart';
import 'package:zeni/core/result/failure.dart';
import 'package:zeni/core/ui/close_page.dart';
import 'package:zeni/core/ui/page_margin.dart';
import 'package:zeni/core/ui/save_button.dart';
import 'package:zeni/features/accounts/presentation/failure_snack_bar.dart';
import 'package:zeni/features/auth/presentation/auth_providers.dart';
import 'package:zeni/features/auth/presentation/email_auth_controller.dart';
import 'package:zeni/features/auth/presentation/password_field.dart';

/// Replaces the password of the account, for who knows the current one.
class ChangePasswordPage extends ConsumerStatefulWidget {
  /// Creates the page.
  const new({super.key});

  @override
  ConsumerState<ChangePasswordPage> createState() => _ChangePasswordPageState();
}

class _ChangePasswordPageState extends ConsumerState<ChangePasswordPage> {
  final _form = GlobalKey<FormState>();
  final _current = TextEditingController();
  final _next = TextEditingController();

  @override
  void dispose() {
    _current.dispose();
    _next.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!(_form.currentState?.validate() ?? false)) return;
    final l10n = context.l10n;
    final messenger = ScaffoldMessenger.of(context);
    final changed = await ref
        .read(emailAuthControllerProvider.notifier)
        .changePassword(current: _current.text, next: _next.text);
    if (!changed) return;
    TextInput.finishAutofillContext();
    showMessageOn(messenger, l10n.passwordChanged);
    if (mounted) closePage(context);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final state = ref.watch(emailAuthControllerProvider);
    final forget = ref.read(emailAuthControllerProvider.notifier).forgetFailure;
    final email = ref.watch(currentEmailProvider);

    return Scaffold(
      appBar: AppBar(title: Text(l10n.changePassword)),
      body: Form(
        key: _form,
        child: AutofillGroup(
          child: ListView(
            padding: const EdgeInsets.all(24).aboveNavigationBar(context),
            children: [
              // What the password manager of the phone files the new one
              // under.
              if (email != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 16),
                  child: Text(
                    email,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
              PasswordField(
                controller: _current,
                label: l10n.currentPasswordLabel,
                helper: l10n.currentPasswordHelp,
                onChanged: forget,
              ),
              const SizedBox(height: 16),
              PasswordField(
                controller: _next,
                label: l10n.newPasswordTitle,
                isNew: true,
                onChanged: forget,
                onSubmitted: () => unawaited(_save()),
              ),
              FormFailure(switch (state) {
                AsyncError(:final Failure error) => error,
                _ => null,
              }, wrongCredentials: l10n.currentPasswordWrong),
              SaveButton(onPressed: state.isLoading ? null : _save),
            ],
          ),
        ),
      ),
    );
  }
}
