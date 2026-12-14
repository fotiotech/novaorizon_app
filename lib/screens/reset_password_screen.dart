import "package:material_ui/material_ui.dart";

import "../auth_scope.dart";
import "../i18n/i18n.dart";
import "../services/app_settings.dart";
import "../services/auth_service.dart";

/// Completes the password reset started by [ForgotPasswordScreen].
///
/// Reached from the emailed link (`/reset-password?token=…`), either through a
/// deep link or the in-app route.
class ResetPasswordScreen extends StatefulWidget {
  const ResetPasswordScreen({super.key, required this.token, this.onDone});

  final String token;
  final VoidCallback? onDone;

  @override
  State<ResetPasswordScreen> createState() => _ResetPasswordScreenState();
}

class _ResetPasswordScreenState extends State<ResetPasswordScreen> {
  final _formKey = GlobalKey<FormState>();
  final _passwordController = TextEditingController();
  final _confirmController = TextEditingController();
  bool _obscure = true;
  bool _done = false;

  @override
  void dispose() {
    _passwordController.dispose();
    _confirmController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    FocusScope.of(context).unfocus();
    final ok = await AuthScope.of(context)
        .resetPassword(token: widget.token, password: _passwordController.text);
    if (!mounted) return;
    if (ok) setState(() => _done = true);
  }

  void _leave() {
    final onDone = widget.onDone;
    if (onDone != null) {
      onDone();
      return;
    }
    Navigator.of(context).popUntil((route) => route.isFirst);
  }

  @override
  Widget build(BuildContext context) {
    final auth = AuthScope.of(context);
    final locale = normalizeLocale(AppSettingsScope.of(context).language);
    return Scaffold(
      appBar: AppBar(title: Text(tr(locale, "app.auth.newPasswordTitle"))),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: _done
                  ? _success(context, locale)
                  : widget.token.trim().isEmpty
                  ? _invalidToken(context, locale)
                  : _form(context, auth, locale),
            ),
          ),
        ),
      ),
    );
  }

  Widget _invalidToken(BuildContext context, String locale) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Icon(
          Icons.link_off_rounded,
          size: 56,
          color: Theme.of(context).colorScheme.error,
        ),
        const SizedBox(height: 16),
        Text(
          tr(locale, "app.auth.invalidLinkTitle"),
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.headlineSmall
              ?.copyWith(fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 10),
        Text(
          tr(locale, "app.auth.invalidLinkBody"),
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 24),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(tr(locale, "auth.backToSignIn")),
        ),
      ],
    );
  }

  Widget _form(BuildContext context, AuthService auth, String locale) {
    return Form(
      key: _formKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            tr(locale, "app.auth.newPasswordTitle"),
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.headlineSmall
                ?.copyWith(fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 8),
          Text(
            tr(locale, "app.auth.newPasswordHint"),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 28),
          TextFormField(
            controller: _passwordController,
            obscureText: _obscure,
            textInputAction: TextInputAction.next,
            autofillHints: const [AutofillHints.newPassword],
            decoration: InputDecoration(
              labelText: tr(locale, "app.auth.newPassword"),
              prefixIcon: const Icon(Icons.lock_outline),
              suffixIcon: IconButton(
                onPressed: () => setState(() => _obscure = !_obscure),
                icon: Icon(
                  _obscure
                      ? Icons.visibility_outlined
                      : Icons.visibility_off_outlined,
                ),
              ),
            ),
            validator: (value) {
              final password = value ?? "";
              if (password.isEmpty) return tr(locale, "auth.enterPassword");
              if (password.length < 8) {
                return tr(locale, "auth.passwordMin");
              }
              return null;
            },
          ),
          const SizedBox(height: 16),
          TextFormField(
            controller: _confirmController,
            obscureText: _obscure,
            textInputAction: TextInputAction.done,
            autofillHints: const [AutofillHints.newPassword],
            onFieldSubmitted: (_) => _submit(),
            decoration: InputDecoration(
              labelText: tr(locale, "app.auth.confirmPassword"),
              prefixIcon: const Icon(Icons.lock_outline),
            ),
            validator: (value) => value != _passwordController.text
                ? tr(locale, "app.auth.passwordsDoNotMatch")
                : null,
          ),
          if (auth.error != null) ...[
            const SizedBox(height: 14),
            Text(
              auth.error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ],
          const SizedBox(height: 22),
          FilledButton(
            onPressed: auth.busy ? null : _submit,
            child: auth.busy
                ? const SizedBox(
                    height: 18,
                    width: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : Text(tr(locale, "app.auth.updatePassword")),
          ),
          const SizedBox(height: 8),
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(tr(locale, "common.cancel")),
          ),
        ],
      ),
    );
  }

  Widget _success(BuildContext context, String locale) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Icon(
          Icons.check_circle_outline_rounded,
          size: 56,
          color: Theme.of(context).colorScheme.primary,
        ),
        const SizedBox(height: 16),
        Text(
          tr(locale, "app.auth.passwordUpdatedTitle"),
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.headlineSmall
              ?.copyWith(fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 10),
        Text(
          tr(locale, "app.auth.passwordUpdatedBody"),
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 24),
        FilledButton(
          onPressed: _leave,
          child: Text(tr(locale, "auth.backToSignIn")),
        ),
      ],
    );
  }
}
