import "package:material_ui/material_ui.dart";

import "../auth_scope.dart";

/// Confirms an email verification token from the emailed link.
class VerifyEmailScreen extends StatefulWidget {
  const VerifyEmailScreen({super.key, required this.token});

  final String token;

  @override
  State<VerifyEmailScreen> createState() => _VerifyEmailScreenState();
}

class _VerifyEmailScreenState extends State<VerifyEmailScreen> {
  bool _loading = false;
  bool _resending = false;
  bool _verified = false;
  String? _localError;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _verify());
  }

  Future<void> _verify() async {
    final token = widget.token.trim();
    if (token.isEmpty) {
      setState(() {
        _localError = "This verification link is missing its token.";
      });
      return;
    }
    setState(() {
      _loading = true;
      _localError = null;
    });
    final ok = await AuthScope.of(context).verifyEmailToken(token);
    if (!mounted) return;
    setState(() {
      _loading = false;
      _verified = ok;
    });
  }

  Future<void> _resend() async {
    final auth = AuthScope.of(context);
    final email = auth.user?.email.trim() ?? "";
    if (email.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text("Sign in to resend the verification email.")),
      );
      return;
    }
    setState(() => _resending = true);
    final ok = await auth.resendVerificationEmail(email);
    if (!mounted) return;
    setState(() => _resending = false);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          ok
              ? "Verification email sent to $email."
              : auth.error ?? "Could not resend the verification email.",
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final auth = AuthScope.of(context);
    final error =
        _localError ?? (auth.error?.isNotEmpty == true ? auth.error : null);
    return Scaffold(
      appBar: AppBar(title: const Text("Verify email")),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (_loading)
                    const Center(child: CircularProgressIndicator())
                  else
                    Icon(
                      _verified
                          ? Icons.verified_outlined
                          : Icons.error_outline_rounded,
                      size: 56,
                      color: _verified
                          ? Theme.of(context).colorScheme.primary
                          : Theme.of(context).colorScheme.error,
                    ),
                  const SizedBox(height: 16),
                  Text(
                    _loading
                        ? "Verifying your email…"
                        : _verified
                        ? "Email verified"
                        : "Could not verify your email",
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.headlineSmall
                        ?.copyWith(fontWeight: FontWeight.w800),
                  ),
                  if (!_loading) ...[
                    const SizedBox(height: 10),
                    Text(
                      _verified
                          ? "Thanks! Your email address is confirmed."
                          : error ?? "The verification link is invalid or has expired.",
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 24),
                    if (_verified)
                      FilledButton(
                        onPressed: () =>
                            Navigator.of(context)
                                .popUntil((route) => route.isFirst),
                        child: const Text("Continue"),
                      )
                    else ...[
                      FilledButton(
                        onPressed: _verify,
                        child: const Text("Try again"),
                      ),
                      const SizedBox(height: 8),
                      OutlinedButton(
                        onPressed: _resending ? null : _resend,
                        child: Text(
                          _resending
                              ? "Sending…"
                              : "Resend verification email",
                        ),
                      ),
                      const SizedBox(height: 8),
                      TextButton(
                        onPressed: () =>
                            Navigator.of(context)
                                .popUntil((route) => route.isFirst),
                        child: const Text("Back to app"),
                      ),
                    ],
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
