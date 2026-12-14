import "package:material_ui/material_ui.dart";

import "../auth_scope.dart";
import "../i18n/i18n.dart";
import "../services/app_settings.dart";

class RegisterScreen extends StatefulWidget {
  const RegisterScreen({super.key, required this.onBack});

  final VoidCallback onBack;

  @override
  State<RegisterScreen> createState() => _RegisterScreenState();
}

class _RegisterScreenState extends State<RegisterScreen> {
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  bool _obscure = true;

  @override
  void dispose() {
    _nameController.dispose();
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    FocusScope.of(context).unfocus();
    await AuthScope.of(context).signup(
      name: _nameController.text,
      email: _emailController.text,
      password: _passwordController.text,
    );
  }

  @override
  Widget build(BuildContext context) {
    final auth = AuthScope.of(context);
    final locale = normalizeLocale(AppSettingsScope.of(context).language);
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Form(
                key: _formKey,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      tr(locale, "app.auth.createAccount"),
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.headlineMedium
                          ?.copyWith(fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 24),
                    TextFormField(
                      controller: _nameController,
                      textInputAction: TextInputAction.next,
                      textCapitalization: TextCapitalization.words,
                      autofillHints: const [AutofillHints.name],
                      decoration: InputDecoration(
                        labelText: tr(locale, "auth.fullName"),
                        prefixIcon: const Icon(Icons.person_outline),
                      ),
                      validator: (value) {
                        final parts = (value ?? "")
                            .trim()
                            .split(RegExp(r"\s+"))
                            .where((part) => part.isNotEmpty)
                            .toList();
                        if (parts.length < 2) {
                          return tr(locale, "auth.enterName");
                        }
                        return null;
                      },
                    ),
                    const SizedBox(height: 16),
                    TextFormField(
                      controller: _emailController,
                      keyboardType: TextInputType.emailAddress,
                      textInputAction: TextInputAction.next,
                      autofillHints: const [AutofillHints.email],
                      decoration: InputDecoration(
                        labelText: tr(locale, "app.auth.email"),
                        prefixIcon: const Icon(Icons.email_outlined),
                      ),
                      validator: (value) {
                        final email = value?.trim() ?? "";
                        if (email.isEmpty) return tr(locale, "auth.enterEmail");
                        if (!RegExp(r"^[^\s@]+@[^\s@]+\.[^\s@]+$")
                            .hasMatch(email)) {
                          return tr(locale, "auth.enterEmail");
                        }
                        return null;
                      },
                    ),
                    const SizedBox(height: 16),
                    TextFormField(
                      controller: _passwordController,
                      obscureText: _obscure,
                      textInputAction: TextInputAction.done,
                      autofillHints: const [AutofillHints.newPassword],
                      onFieldSubmitted: (_) => _submit(),
                      decoration: InputDecoration(
                        labelText: tr(locale, "auth.password"),
                        helperText: tr(locale, "app.auth.passwordHelper"),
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
                        if (password.length < 8) {
                          return tr(locale, "auth.passwordMin");
                        }
                        if (!RegExp(r"[A-Za-z]").hasMatch(password)) {
                          return tr(locale, "auth.passwordLetter");
                        }
                        if (!RegExp(r"[0-9]").hasMatch(password)) {
                          return tr(locale, "auth.passwordNumber");
                        }
                        if (!RegExp(r"[^A-Za-z0-9]").hasMatch(password)) {
                          return tr(locale, "auth.passwordSpecial");
                        }
                        return null;
                      },
                    ),
                    if (auth.error != null) ...[
                      const SizedBox(height: 16),
                      Text(
                        auth.error!,
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.error,
                        ),
                      ),
                    ],
                    const SizedBox(height: 24),
                    FilledButton(
                      onPressed: auth.busy ? null : _submit,
                      child: auth.busy
                          ? const SizedBox(
                              height: 18,
                              width: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : Text(tr(locale, "app.auth.createAccount")),
                    ),
                    const SizedBox(height: 12),
                    TextButton(
                      onPressed: auth.busy ? null : widget.onBack,
                      child: Text(tr(locale, "auth.backToSignIn")),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
