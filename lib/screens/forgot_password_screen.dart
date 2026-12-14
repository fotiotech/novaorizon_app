import "package:material_ui/material_ui.dart";

import "../auth_scope.dart";
import "../i18n/i18n.dart";
import "../services/app_settings.dart";
import "../services/auth_service.dart";

/// Requests a password-reset email (`POST /api/auth/forgot-password`).
class ForgotPasswordScreen extends StatefulWidget {
  const ForgotPasswordScreen({super.key, this.initialEmail = ""});

  final String initialEmail;

  @override
  State<ForgotPasswordScreen> createState() => _ForgotPasswordScreenState();
}

class _ForgotPasswordScreenState extends State<ForgotPasswordScreen> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _emailController;
  bool _sent = false;

  @override
  void initState() {
    super.initState();
    _emailController = TextEditingController(text: widget.initialEmail);
  }

  @override
  void dispose() {
    _emailController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    FocusScope.of(context).unfocus();
    final ok = await AuthScope.of(context)
        .requestPasswordReset(_emailController.text);
    if (!mounted) return;
    if (ok) setState(() => _sent = true);
  }

  @override
  Widget build(BuildContext context) {
    final auth = AuthScope.of(context);
    final locale = normalizeLocale(AppSettingsScope.of(context).language);
    return Scaffold(
      appBar: AppBar(title: Text(tr(locale, "auth.resetPassword"))),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: _sent
                  ? _success(context, locale)
                  : _form(context, auth, locale),
            ),
          ),
        ),
      ),
    );
  }

  Widget _form(BuildContext context, AuthService auth, String locale) {
    return Form(
      key: _formKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Icon(Icons.lock_reset_rounded, size: 56),
          const SizedBox(height: 16),
          Text(
            tr(locale, "app.auth.forgotTitle"),
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.headlineSmall
                ?.copyWith(fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 8),
          Text(
            tr(locale, "app.auth.forgotBody"),
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodyMedium,
          ),
          const SizedBox(height: 28),
          TextFormField(
            controller: _emailController,
            keyboardType: TextInputType.emailAddress,
            textInputAction: TextInputAction.done,
            autofillHints: const [AutofillHints.email],
            onFieldSubmitted: (_) => _submit(),
            decoration: InputDecoration(
              labelText: tr(locale, "app.auth.email"),
              prefixIcon: const Icon(Icons.email_outlined),
            ),
            validator: (value) {
              final email = value?.trim() ?? "";
              if (email.isEmpty) return tr(locale, "auth.enterEmail");
              if (!RegExp(r"^[^\s@]+@[^\s@]+\.[^\s@]+$").hasMatch(email)) {
                return tr(locale, "auth.enterEmail");
              }
              return null;
            },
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
                : Text(tr(locale, "auth.sendResetLink")),
          ),
          const SizedBox(height: 8),
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(tr(locale, "auth.backToSignIn")),
          ),
        ],
      ),
    );
  }

  Widget _success(BuildContext context, String locale) {
    final email = _emailController.text.trim();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Icon(
          Icons.mark_email_read_outlined,
          size: 56,
          color: Theme.of(context).colorScheme.primary,
        ),
        const SizedBox(height: 16),
        Text(
          tr(locale, "app.auth.checkEmail"),
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.headlineSmall
              ?.copyWith(fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 10),
        Text(
          "${tr(locale, "app.auth.sentBody", vars: {"email": email})} "
          "${tr(locale, "app.auth.sentBodyHint")}",
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.bodyMedium,
        ),
        const SizedBox(height: 8),
        Text(
          tr(locale, "app.auth.expiryNote"),
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.bodySmall,
        ),
        const SizedBox(height: 28),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(tr(locale, "auth.backToSignIn")),
        ),
        const SizedBox(height: 8),
        TextButton(
          onPressed: () => setState(() => _sent = false),
          child: Text(tr(locale, "app.auth.useDifferentEmail")),
        ),
      ],
    );
  }
}
