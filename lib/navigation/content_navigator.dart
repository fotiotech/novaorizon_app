import "package:material_ui/material_ui.dart";
import "package:url_launcher/url_launcher.dart";

import "../config.dart";
import "../services/api_client.dart";
import "../screens/category_screen.dart";
import "../screens/content_detail_screen.dart";
import "../screens/product_detail_screen.dart";
import "../screens/store_profile_screen.dart";

/// Routes storefront content cards to native app destinations.
class ContentNavigator {
  const ContentNavigator._();

  static Future<void> open(
    BuildContext context,
    Map<String, dynamic> item, {
    String? storeId,
  }) async {
    final type = item["contentType"]?.toString() ?? "";
    final id = item["_id"]?.toString() ?? "";
    final href = item["href"]?.toString() ?? "";

    if (type == "Product" && id.isNotEmpty) {
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => ProductDetailScreen(productId: id, storeId: storeId),
        ),
      );
      return;
    }

    if (type == "Category" && id.isNotEmpty) {
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) =>
              CategoryScreen(initialCategoryId: id, storeId: storeId),
        ),
      );
      return;
    }

    if (type == "Page") {
      final pagePath = _sameSitePagePath(href);
      if (pagePath == null) {
        final external = _safeExternalUri(href);
        if (external != null) {
          await launchUrl(external, mode: LaunchMode.externalApplication);
        }
        return;
      }
      final slug = pagePath
          .split("/")
          .where((part) => part.isNotEmpty)
          .lastOrNull;
      if (slug == null) return;
      await _push(
        context,
        ContentDetailScreen(
          contentType: type,
          identifier: slug,
          initialItem: item,
        ),
      );
      return;
    }

    const supportedTypes = {"Brand", "Collection", "Promotion"};
    if (supportedTypes.contains(type) && id.isNotEmpty) {
      await _push(
        context,
        ContentDetailScreen(
          contentType: type,
          identifier: id,
          initialItem: item,
          storeId: storeId,
        ),
      );
      return;
    }

    final external = _safeExternalUri(href);
    if (external != null) {
      await launchUrl(external, mode: LaunchMode.externalApplication);
    }
  }

  /// Opens a storefront content link (relative or absolute) natively.
  ///
  /// Used by block CTAs, hero buttons, tiles, notifications and deep links.
  /// The backend resolves ids/slugs; if it is unreachable we fall back to
  /// parsing id-based links locally, then to the system browser.
  static Future<void> openHref(
    BuildContext context,
    String href, {
    String? storeId,
  }) async {
    final rawHref = _normalizeHref(href);
    if (rawHref.isEmpty) return;

    final uri = _resolveSameSiteUri(rawHref);
    if (uri == null) {
      final external = _safeExternalUri(rawHref);
      if (external != null) {
        await launchUrl(external, mode: LaunchMode.externalApplication);
      }
      return;
    }

    final path = uri.path.isEmpty ? "/" : uri.path;
    final pathWithQuery = uri.hasQuery ? "$path?${uri.query}" : path;

    try {
      final api = ApiClient();
      final query = <String, String>{
        "url": pathWithQuery,
        if (storeId?.isNotEmpty == true) "storeId": storeId!,
      };
      final resolved = await api.get(
        "/api/catalog/resolve-link?${Uri(queryParameters: query).query}",
      );
      if (!context.mounted) return;
      if (resolved is Map && resolved["contentType"] != null) {
        final opened = await _openResolvedLink(
          context,
          contentType: resolved["contentType"]?.toString() ?? "",
          identifier: resolved["identifier"]?.toString() ?? "",
          slug: resolved["slug"]?.toString(),
          href: pathWithQuery,
          storeId: storeId,
        );
        if (opened) return;
      }
    } on ApiException {
      // Fall through to local parsing.
    } catch (_) {
      // Fall through to local parsing.
    }

    if (!context.mounted) return;
    if (await _openParsedPath(context, path, href: pathWithQuery)) return;

    final external = _safeExternalUri(rawHref);
    if (external != null) {
      await launchUrl(external, mode: LaunchMode.externalApplication);
    }
  }

  static String _normalizeHref(String href) {
    final raw = href.trim();
    if (raw.isEmpty || raw.startsWith("#")) return "";
    // Custom scheme links (novaorizon://...) are converted by the deep-link
    // handler into regular content paths before they reach this point.
    return raw;
  }

  static Uri? _resolveSameSiteUri(String href) {
    final raw = href.trim();
    if (raw.isEmpty || raw.startsWith("#")) return null;
    final base = Uri.tryParse(AppConfig.webBaseUrl);
    final parsed = Uri.tryParse(raw);
    if (base == null || parsed == null) return null;
    final uri = parsed.hasScheme ? parsed : base.resolveUri(parsed);
    if (uri.scheme != "https" && uri.scheme != "http") return null;
    final baseHost = base.host.toLowerCase().replaceFirst(
      RegExp(r"^www\."),
      "",
    );
    final host = uri.host.toLowerCase().replaceFirst(RegExp(r"^www\."), "");
    if (host != baseHost) return null;
    return uri;
  }

  static Future<bool> _openResolvedLink(
    BuildContext context, {
    required String contentType,
    required String identifier,
    required String? slug,
    required String href,
    String? storeId,
  }) async {
    if (contentType.isEmpty || identifier.isEmpty) return false;
    final initialItem = <String, dynamic>{"name": "", "href": href};
    switch (contentType) {
      case "Product":
        await _push(
          context,
          ProductDetailScreen(productId: identifier, storeId: storeId),
        );
        return true;
      case "Category":
        await _push(
          context,
          CategoryScreen(initialCategoryId: identifier, storeId: storeId),
        );
        return true;
      case "Page":
        await _push(
          context,
          ContentDetailScreen(
            contentType: contentType,
            identifier: slug?.isNotEmpty == true ? slug! : identifier,
            initialItem: initialItem,
          ),
        );
        return true;
      case "Store":
        await _push(context, StoreProfileScreen(storeIdentifier: identifier));
        return true;
      case "Brand":
      case "Collection":
      case "Promotion":
        await _push(
          context,
          ContentDetailScreen(
            contentType: contentType,
            identifier: identifier,
            initialItem: initialItem,
            storeId: storeId,
          ),
        );
        return true;
      default:
        return false;
    }
  }

  /// Local fallback for id-based links when the resolver is unreachable.
  static Future<bool> _openParsedPath(
    BuildContext context,
    String path, {
    required String href,
  }) async {
    final segments = Uri.parse(path).pathSegments
        .where((segment) => segment.isNotEmpty)
        .toList();
    if (segments.isEmpty) return false;
    final head = segments.first.toLowerCase();
    final tail = segments.last;
    final initialItem = <String, dynamic>{"name": "", "href": href};

    if (head == "brandstore") {
      final uri = Uri.tryParse(href);
      final brandId = uri?.queryParameters["brandId"] ?? "";
      if (!_isObjectId(brandId)) return false;
      await _push(
        context,
        ContentDetailScreen(
          contentType: "Brand",
          identifier: brandId,
          initialItem: initialItem,
        ),
      );
      return true;
    }

    switch (head) {
      case "products":
        if (!_isObjectId(tail)) return false;
        await _push(context, ProductDetailScreen(productId: tail));
        return true;
      case "category":
        if (!_isObjectId(tail)) return false;
        await _push(context, CategoryScreen(initialCategoryId: tail));
        return true;
      case "collections":
        if (!_isObjectId(tail)) return false;
        await _push(
          context,
          ContentDetailScreen(
            contentType: "Collection",
            identifier: tail,
            initialItem: initialItem,
          ),
        );
        return true;
      case "brands":
        if (!_isObjectId(tail)) return false;
        await _push(
          context,
          ContentDetailScreen(
            contentType: "Brand",
            identifier: tail,
            initialItem: initialItem,
          ),
        );
        return true;
      case "promotions":
        if (!_isObjectId(tail)) return false;
        await _push(
          context,
          ContentDetailScreen(
            contentType: "Promotion",
            identifier: tail,
            initialItem: initialItem,
          ),
        );
        return true;
      case "pages":
        if (segments.length < 2) return false;
        await _push(
          context,
          ContentDetailScreen(
            contentType: "Page",
            identifier: segments[1],
            initialItem: initialItem,
          ),
        );
        return true;
      case "stores":
        if (segments.length < 2) return false;
        await _push(context, StoreProfileScreen(storeIdentifier: segments[1]));
        return true;
      default:
        return false;
    }
  }

  static bool _isObjectId(String value) =>
      RegExp(r"^[a-f0-9]{24}$", caseSensitive: false).hasMatch(value);

  static Future<void> _push(BuildContext context, Widget screen) async {
    await Navigator.of(context)
        .push(MaterialPageRoute<void>(builder: (_) => screen));
  }

  static String? _sameSitePagePath(String href) {
    if (href.trim().isEmpty) return null;
    final uri = _resolveSameSiteUri(href);
    if (uri == null) return null;
    final segments = uri.pathSegments;
    if (segments.length < 2 || segments.first != "pages") return null;
    return "/${segments.take(2).join("/")}";
  }

  static Uri? _safeExternalUri(String href) {
    if (href.trim().isEmpty) return null;
    final base = Uri.tryParse(AppConfig.webBaseUrl);
    final parsed = Uri.tryParse(href.trim());
    if (base == null || parsed == null) return null;
    final uri = parsed.hasScheme ? parsed : base.resolveUri(parsed);
    return uri.scheme == "https" || uri.scheme == "http" ? uri : null;
  }
}

extension _LastOrNull<T> on Iterable<T> {
  T? get lastOrNull => isEmpty ? null : last;
}
