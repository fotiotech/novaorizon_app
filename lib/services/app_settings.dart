import "package:material_ui/material_ui.dart";
import "package:shared_preferences/shared_preferences.dart";

import "api_client.dart";

class AppSettings extends ChangeNotifier {
  static const _languageKey = "novaorizon.settings.language";
  static const _themeKey = "novaorizon.settings.theme";

  static const supportedLanguages = {"en", "fr"};
  static const supportedThemes = {"light", "dark", "system"};

  String language = "en";
  String theme = "system";

  Locale get locale => Locale(language);

  ThemeMode get themeMode => switch (theme) {
    "light" => ThemeMode.light,
    "dark" => ThemeMode.dark,
    _ => ThemeMode.system,
  };

  Future<void> initialize() async {
    final preferences = await SharedPreferences.getInstance();
    final storedLanguage = preferences.getString(_languageKey);
    final storedTheme = preferences.getString(_themeKey);
    if (storedLanguage != null && supportedLanguages.contains(storedLanguage)) {
      language = storedLanguage;
      ApiClient.defaultLocale = language;
    }
    if (storedTheme != null && supportedThemes.contains(storedTheme)) {
      theme = storedTheme;
    }
    notifyListeners();
  }

  Future<void> applyPreferences(Map<String, dynamic> preferences) async {
    final nextLanguage = preferences["language"]?.toString();
    final nextTheme = preferences["theme"]?.toString();
    var changed = false;

    final storage = await SharedPreferences.getInstance();
    if (nextLanguage != null && supportedLanguages.contains(nextLanguage)) {
      if (language != nextLanguage) changed = true;
      language = nextLanguage;
      ApiClient.defaultLocale = language;
      await storage.setString(_languageKey, language);
    }
    if (nextTheme != null && supportedThemes.contains(nextTheme)) {
      if (theme != nextTheme) changed = true;
      theme = nextTheme;
      await storage.setString(_themeKey, theme);
    }
    if (changed) notifyListeners();
  }
}

class AppSettingsScope extends InheritedNotifier<AppSettings> {
  const AppSettingsScope({
    super.key,
    required super.notifier,
    required super.child,
  });

  static AppSettings of(BuildContext context) {
    final scope = context
        .dependOnInheritedWidgetOfExactType<AppSettingsScope>();
    assert(scope != null, "AppSettingsScope was not found above this context.");
    return scope!.notifier!;
  }
}
