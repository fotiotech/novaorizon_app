import "dart:async";

import "package:material_ui/material_ui.dart";
import "package:flutter_localizations/flutter_localizations.dart"
    show GlobalWidgetsLocalizations;

import "auth_scope.dart";
import "cart_scope.dart";
import "navigation/content_navigator.dart";
import "screens/app_shell.dart";
import "screens/reset_password_screen.dart";
import "screens/verify_email_screen.dart";
import "services/auth_service.dart";
import "services/app_settings.dart";
import "services/cart_service.dart";
import "services/deep_links.dart";
import "theme/app_theme.dart";

/// App-wide navigator, also used by deep links that arrive before or after the
/// first frame.
final GlobalKey<NavigatorState> appNavigatorKey = GlobalKey<NavigatorState>();

void main() {
  runApp(const NovaorizonApp());
}

class NovaorizonApp extends StatefulWidget {
  const NovaorizonApp({super.key});

  @override
  State<NovaorizonApp> createState() => _NovaorizonAppState();
}

class _NovaorizonAppState extends State<NovaorizonApp> {
  late final AuthService _auth;
  late final CartService _cart;
  late final DeepLinkService _deepLinks;
  AppSettings? _settings;
  String? _pendingDeepLink;

  AppSettings get _appSettings => _settings ??= AppSettings()..initialize();

  @override
  void initState() {
    super.initState();
    _auth = AuthService()..initialize();
    _cart = CartService(_auth.api, _auth)..initialize();
    _settings = AppSettings()..initialize();
    _deepLinks = DeepLinkService(onLink: _handleDeepLink)..start();
  }

  Future<void> _handleDeepLink(String href) async {
    if (!mounted) return;
    _pendingDeepLink = href;
    _flushDeepLink();
  }

  void _flushDeepLink() {
    final href = _pendingDeepLink;
    if (href == null) return;
    final context = appNavigatorKey.currentContext;
    if (context == null) {
      // The navigator is not mounted yet (cold start); retry next frame.
      WidgetsBinding.instance.addPostFrameCallback((_) => _flushDeepLink());
      return;
    }
    _pendingDeepLink = null;
    final uri = Uri.tryParse(href);
    final path = uri?.path ?? "";
    final token = uri?.queryParameters["token"] ?? "";
    final navigator = appNavigatorKey.currentState;
    if (navigator != null && path == "/reset-password") {
      unawaited(
        navigator.push(
          MaterialPageRoute<void>(
            builder: (_) => ResetPasswordScreen(
              token: token,
              onDone: () => appNavigatorKey.currentState?.popUntil(
                (route) => route.isFirst,
              ),
            ),
          ),
        ),
      );
      return;
    }
    if (navigator != null && path == "/verify") {
      unawaited(
        navigator.push(
          MaterialPageRoute<void>(
            builder: (_) => VerifyEmailScreen(token: token),
          ),
        ),
      );
      return;
    }
    unawaited(ContentNavigator.openHref(context, href));
  }

  @override
  void dispose() {
    _deepLinks.dispose();
    _cart.dispose();
    _auth.dispose();
    _settings?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final settings = _appSettings;
    if (_pendingDeepLink != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _flushDeepLink());
    }
    return AppSettingsScope(
      notifier: settings,
      child: AuthScope(
        notifier: _auth,
        child: CartScope(
          notifier: _cart,
          child: const _NovaorizonMaterialApp(),
        ),
      ),
    );
  }
}

class _NovaorizonMaterialApp extends StatelessWidget {
  const _NovaorizonMaterialApp();

  @override
  Widget build(BuildContext context) {
    final settings = AppSettingsScope.of(context);
    return MaterialApp(
      navigatorKey: appNavigatorKey,
      title: "Novaorizon",
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light(),
      darkTheme: AppTheme.dark(),
      themeMode: settings.themeMode,
      locale: settings.locale,
      supportedLocales: const [
        Locale("en"),
        Locale("fr"),
        Locale("es"),
        Locale("ar"),
        Locale("pt"),
        Locale("sw"),
      ],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
      ],
      home: const AuthGate(),
    );
  }
}

class AuthGate extends StatelessWidget {
  const AuthGate({super.key});

  @override
  Widget build(BuildContext context) {
    final auth = AuthScope.of(context);
    if (!auth.initialized) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    return const AppShell();
  }
}
