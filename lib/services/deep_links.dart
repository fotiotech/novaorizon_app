import "dart:async";

import "package:app_links/app_links.dart";

import "../config.dart";

/// Listens for incoming app links and turns them into storefront URLs.
class DeepLinkService {
  DeepLinkService({required this.onLink});

  final Future<void> Function(String href) onLink;
  final AppLinks _appLinks = AppLinks();
  StreamSubscription<Uri>? _subscription;
  bool _started = false;

  Future<void> start() async {
    if (_started) return;
    _started = true;
    try {
      final initial = await _appLinks.getInitialLink();
      if (initial != null) _dispatch(initial);
    } catch (_) {
      // A cold-start link is best effort; the app still opens normally.
    }
    _subscription = _appLinks.uriLinkStream.listen(
      _dispatch,
      onError: (_) {
        // Ignore malformed links.
      },
    );
  }

  void _dispatch(Uri uri) {
    final href = storefrontHrefFromDeepLink(uri);
    if (href == null || href.isEmpty) return;
    unawaited(onLink(href));
  }

  Future<void> dispose() async {
    await _subscription?.cancel();
    _subscription = null;
  }
}

/// Converts an incoming deep link into a storefront content URL.
///
/// Supported shapes:
///   `https://novaorizon.com/products/<slug>/<id>`   (App Link / Universal Link)
///   `novaorizon://products/<slug>/<id>`             (custom scheme)
///   `novaorizon://open?url=https%3A%2F%2F...`       (encoded content URL)
String? storefrontHrefFromDeepLink(Uri uri) {
  final scheme = uri.scheme.toLowerCase();
  if (scheme == "http" || scheme == "https") return uri.toString();
  if (scheme != "novaorizon" && scheme != "com.novaorizon.novaorizon") {
    return null;
  }

  final base = Uri.tryParse(AppConfig.webBaseUrl);
  if (base == null) return null;

  if (uri.host == "open") {
    final target =
        uri.queryParameters["url"] ?? uri.queryParameters["href"] ?? "";
    if (target.trim().isEmpty) return null;
    final parsed = Uri.tryParse(target.trim());
    if (parsed == null) return null;
    return (parsed.hasScheme ? parsed : base.resolveUri(parsed)).toString();
  }

  if (uri.host.isEmpty && uri.path.isEmpty) return null;
  final path = uri.host.isEmpty ? uri.path : "/${uri.host}${uri.path}";
  final resolved = base.resolve(path);
  if (uri.hasQuery) {
    return resolved.replace(queryParameters: uri.queryParameters).toString();
  }
  return resolved.toString();
}
