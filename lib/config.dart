class AppConfig {
  /// Override for local development:
  /// flutter run --dart-define=API_BASE_URL=http://10.0.2.2:3000
  static const String apiBaseUrl = String.fromEnvironment(
    "API_BASE_URL",
    defaultValue: "https://api.novaorizon.com",
  );

  static const String webBaseUrl = String.fromEnvironment(
    "WEB_BASE_URL",
    defaultValue: "https://novaorizon.com",
  );

  /// Seller workspace / onboarding host.
  static const String adminBaseUrl = String.fromEnvironment(
    "ADMIN_BASE_URL",
    defaultValue: "https://admin.novaorizon.com",
  );

  /// Keep checkout on COD until online payments are enabled for the web app
  /// and configured for storefront orders.
  static const bool onlinePaymentsEnabled = bool.fromEnvironment(
    "ONLINE_PAYMENTS_ENABLED",
    defaultValue: false,
  );
}
