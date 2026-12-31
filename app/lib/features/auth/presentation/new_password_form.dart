import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zeni/app/router/routes.dart';
import 'package:zeni/core/l10n/l10n.dart';
import 'package:zeni/core/result/failure.dart';
import 'package:zeni/core/ui/page_margin.dart';
import 'package:zeni/core/ui/save_button.dart';
import 'package:zeni/features/accounts/presentation/failure_snack_bar.dart';
import 'package:zeni/features/auth/domain/entities/auth_link.dart';
import 'package:zeni/features/auth/presentation/auth_providers.dart';
import 'package:zeni/features/auth/presentation/email_auth_controller.dart';
import 'package:zeni/features/auth/presentation/password_field.dart';

/// Asks for the password of the account that the link or the code of a mail
/// has just opened, then opens the app.
///
/// Only the page that opened that session shows it: nowhere else may a
/// password be chosen without the current one.
class NewPasswordForm extends ConsumerStatefulWidget {
  /// Creates the form.
  const new({required this.link, super.key});

  /// What the mail was for.
  final AuthLink link;

  @override
  ConsumerState<NewPasswordForm> createState() => _NewPasswordFormState();
}

class _NewPasswordFormState extends ConsumerState<NewPasswordForm> {
  final _form = GlobalKey<FormState>();
  final _password = TextEditingController();

  @override
  void dispose() {
    _password.dispose();
    super.dispose();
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
    return Form(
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
    );
  }
}
