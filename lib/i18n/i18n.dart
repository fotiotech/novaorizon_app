// Small runtime for the shared EN/FR message bundles.
import "messages_generated.dart";

String normalizeLocale(String? value) {
  final locale = (value ?? "").trim().toLowerCase();
  final short = locale.length >= 2 ? locale.substring(0, 2) : "en";
  return kSupportedLocales.contains(short) ? short : "en";
}

String tr(
  String locale,
  String key, {
  String? fallback,
  Map<String, String>? vars,
}) {
  var text =
      kMessages[locale]?[key] ?? kMessages["en"]?[key] ?? fallback ?? key;
  if (vars != null) {
    for (final entry in vars.entries) {
      text = text.replaceAll("{${entry.key}}", entry.value);
    }
  }
  return text;
}