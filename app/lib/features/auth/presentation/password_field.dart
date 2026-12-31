import 'package:material_ui/material_ui.dart';
import 'package:zeni/core/l10n/l10n.dart';
import 'package:zeni/core/result/failure.dart';
import 'package:zeni/features/auth/domain/entities/credentials.dart';

/// A field for a password: hidden until its reader asks to see it, and known
/// to the password manager of the phone.
class PasswordField extends StatefulWidget {
  /// Creates the field.
  const new({
    required this.controller,
    required this.label,
    this.isNew = false,
    this.helper,
    this.onChanged,
    this.onSubmitted,
    super.key,
  });

  /// What is typed. Nothing else keeps it.
  final TextEditingController controller;

  /// What the password is for.
  final String label;

  /// Whether the password is being chosen: the rule shows, and the password
  /// manager offers to make one up and to keep it.
  final bool isNew;

  /// What helps to fill the field, when the password is not a new one.
  final String? helper;

  /// Called when what is typed changes.
  final VoidCallback? onChanged;

  /// Called when the keyboard ends the form.
  final VoidCallback? onSubmitted;

  @override
  State<PasswordField> createState() => _PasswordFieldState();
}

class _PasswordFieldState extends State<PasswordField> {
  bool _isShown = false;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return TextFormField(
      controller: widget.controller,
      obscureText: !_isShown,
      // Neither the keyboard nor its dictionary learns it.
      autocorrect: false,
      enableSuggestions: false,
      keyboardType: TextInputType.visiblePassword,
      autofillHints: [
        if (widget.isNew) AutofillHints.newPassword else AutofillHints.password,
      ],
      textInputAction: widget.onSubmitted == null
          ? TextInputAction.next
          : TextInputAction.done,
      onChanged: (_) => widget.onChanged?.call(),
      onFieldSubmitted: (_) => widget.onSubmitted?.call(),
      decoration: InputDecoration(
        labelText: widget.label,
        helperText: widget.isNew
            ? l10n.passwordRule(PasswordRule.minLength)
            : widget.helper,
        helperMaxLines: 5,
        suffixIcon: IconButton(
          tooltip: _isShown ? l10n.passwordHide : l10n.passwordShow,
          icon: Icon(
            _isShown
                ? Icons.visibility_off_outlined
                : Icons.visibility_outlined,
          ),
          onPressed: () => setState(() => _isShown = !_isShown),
        ),
      ),
      validator: (value) {
        final password = value ?? '';
        if (!widget.isNew) {
          return password.isEmpty ? l10n.passwordMissing : null;
        }
        if (PasswordRule.isTooLong(password)) return l10n.passwordTooLong;
        return PasswordRule.accepts(password)
            ? null
            : l10n.passwordRule(PasswordRule.minLength);
      },
    );
  }
}

/// A field for the address of an account.
class EmailField extends StatelessWidget {
  /// Creates the field.
  const new({required this.controller, this.onChanged, super.key});

  /// What is typed.
  final TextEditingController controller;

  /// Called when what is typed changes.
  final VoidCallback? onChanged;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return TextFormField(
      controller: controller,
      autocorrect: false,
      keyboardType: TextInputType.emailAddress,
      textInputAction: TextInputAction.next,
      autofillHints: const [AutofillHints.username, AutofillHints.email],
      onChanged: (_) => onChanged?.call(),
      decoration: InputDecoration(labelText: l10n.emailLabel),
      validator: (value) =>
          isEmailAddress((value ?? '').trim()) ? null : l10n.emailInvalid,
    );
  }
}

/// Why the last try of a form failed, read aloud when it comes; nothing when
/// [failure] is `null`.
class FormFailure extends StatelessWidget {
  /// Creates the text.
  const new(this.failure, {this.wrongCredentials, super.key});

  /// What went wrong.
  final Failure? failure;

  /// What to say of wrong credentials, where the form only asks for one.
  final String? wrongCredentials;

  @override
  Widget build(BuildContext context) {
    final failure = this.failure;
    if (failure == null) return const SizedBox(height: 24);
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 16),
      child: Semantics(
        liveRegion: true,
        child: Text(
          failure is WrongCredentialsFailure && wrongCredentials != null
              ? wrongCredentials!
              : context.l10n.failureMessage(failure),
          style: theme.textTheme.bodyMedium?.copyWith(
            color: theme.colorScheme.error,
          ),
        ),
      ),
    );
  }
}
