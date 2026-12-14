import "package:material_ui/material_ui.dart";

import "../i18n/i18n.dart";
import "../navigation/content_navigator.dart";
import "../services/api_client.dart";
import "../services/app_settings.dart";

class ContentDetailScreen extends StatefulWidget {
  const ContentDetailScreen({
    super.key,
    required this.contentType,
    required this.identifier,
    required this.initialItem,
    this.storeId,
  });

  final String contentType;
  final String identifier;
  final Map<String, dynamic> initialItem;
  final String? storeId;

  @override
  State<ContentDetailScreen> createState() => _ContentDetailScreenState();
}

class _ContentDetailScreenState extends State<ContentDetailScreen> {
  final ApiClient _api = ApiClient();
  Map<String, dynamic>? _content;
  List<Map<String, dynamic>> _items = [];
  String? _error;
  bool _loading = true;
  bool _loadStarted = false;
  String _locale = "en";

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _locale = normalizeLocale(AppSettingsScope.of(context).language);
    if (!_loadStarted) {
      _loadStarted = true;
      _load();
    }
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final query = <String, String>{};
      if (widget.storeId?.isNotEmpty == true) {
        query["storeId"] = widget.storeId!;
      }
      dynamic raw;
      Map<String, dynamic>? content;
      List<Map<String, dynamic>> items = [];

      switch (widget.contentType) {
        case "Brand":
          raw = await _api.get("/api/catalog/brands");
          final brands = _asMaps(raw);
          content = _findById(brands, widget.identifier);
          if (content != null) {
            final productsQuery = {
              if (widget.storeId?.isNotEmpty == true)
                "storeId": widget.storeId!,
            };
            final path =
                "/api/catalog/brands/${Uri.encodeComponent(widget.identifier)}/products";
            final productResponse = await _api.get(
              _withQuery(path, productsQuery),
            );
            items = _asMaps(productResponse).map(_asProductItem).toList();
          }
          break;
        case "Collection":
          raw = await _api.get(
            _withQuery("/api/catalog/collections", {
              "id": widget.identifier,
              "status": "active",
              "resolveRecommendations": "true",
              ...query,
            }),
          );
          final rows = _asMaps(raw);
          final row = rows.cast<Map<String, dynamic>?>().firstWhere(
            (entry) =>
                entry?["collection"] is Map &&
                (entry!["collection"] as Map)["_id"]?.toString() ==
                    widget.identifier,
            orElse: () => rows.isEmpty ? null : rows.first,
          );
          if (row != null) {
            content = row["collection"] is Map
                ? Map<String, dynamic>.from(row["collection"] as Map)
                : null;
            items = _asMaps(row["items"]);
          }
          break;
        case "Promotion":
          raw = await _api.get(
            _withQuery(
              "/api/catalog/promotions/${Uri.encodeComponent(widget.identifier)}",
              query,
            ),
          );
          if (raw is Map) {
            content = raw["promotion"] is Map
                ? Map<String, dynamic>.from(raw["promotion"] as Map)
                : null;
            items = _asMaps(raw["products"]);
          }
          break;
        case "Page":
          raw = await _api.get(
            _withQuery(
              "/api/pages/by-slug/${Uri.encodeComponent(widget.identifier)}",
              {"locale": _locale},
            ),
          );
          content = raw is Map && raw["page"] is Map
              ? Map<String, dynamic>.from(raw["page"] as Map)
              : raw is Map
              ? Map<String, dynamic>.from(raw)
              : null;
          break;
      }

      if (!mounted) return;
      if (content == null) {
        throw const ApiException("This content is unavailable.");
      }
      setState(() {
        _content = content;
        _items = items;
        _loading = false;
      });
    } on ApiException catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error.message;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _error = "Could not load this content.";
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final title = _title;
    return Scaffold(
      appBar: AppBar(title: Text(title), centerTitle: false),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
          ? _LoadError(message: _error!, onRetry: _load)
          : RefreshIndicator(
              onRefresh: _load,
              child: CustomScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                slivers: [
                  SliverToBoxAdapter(child: _header(context)),
                  if (widget.contentType == "Page")
                    SliverToBoxAdapter(child: _pageBody(context))
                  else ...[
                    SliverPadding(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 10),
                      sliver: SliverToBoxAdapter(
                        child: Text(
                          _sectionTitle,
                          style: Theme.of(context).textTheme.titleLarge
                              ?.copyWith(fontWeight: FontWeight.w800),
                        ),
                      ),
                    ),
                    if (_items.isEmpty)
                      const SliverFillRemaining(
                        hasScrollBody: false,
                        child: Center(child: Text("No items to show yet.")),
                      )
                    else
                      SliverPadding(
                        padding: const EdgeInsets.fromLTRB(12, 0, 12, 24),
                        sliver: SliverGrid.builder(
                          itemCount: _items.length,
                          gridDelegate:
                              const SliverGridDelegateWithFixedCrossAxisCount(
                                crossAxisCount: 2,
                                mainAxisSpacing: 14,
                                crossAxisSpacing: 12,
                                childAspectRatio: 0.64,
                              ),
                          itemBuilder: (context, index) => _ContentItemCard(
                            item: _items[index],
                            storeId: widget.storeId,
                          ),
                        ),
                      ),
                  ],
                ],
              ),
            ),
    );
  }

  String get _title {
    final content = _content;
    if (content == null) {
      return widget.initialItem["name"]?.toString() ?? widget.contentType;
    }
    if (widget.contentType == "Page") {
      return content["title"]?.toString() ??
          widget.initialItem["name"]?.toString() ??
          "Page";
    }
    return content["displayLabel"]?.toString().trim().isNotEmpty == true
        ? content["displayLabel"].toString()
        : content["name"]?.toString() ??
              widget.initialItem["name"]?.toString() ??
              widget.contentType;
  }

  String get _sectionTitle => switch (widget.contentType) {
    "Brand" => "Products",
    "Collection" => "Collection items",
    "Promotion" => "Eligible products",
    _ => "Items",
  };

  Widget _header(BuildContext context) {
    final content = _content ?? widget.initialItem;
    final image = _imageUrl(content, widget.contentType).trim();
    final description = (content["description"] ?? content["excerpt"] ?? "")
        .toString()
        .trim();
    final code = content["code"]?.toString().trim() ?? "";
    final discountValue = content["discountValue"];
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (image.isNotEmpty)
            ClipRRect(
              borderRadius: BorderRadius.circular(18),
              child: AspectRatio(
                aspectRatio: 1.7,
                child: Image.network(
                  image,
                  fit: BoxFit.cover,
                  errorBuilder: (_, _, _) => _imageFallback(context),
                ),
              ),
            ),
          if (image.isNotEmpty) const SizedBox(height: 14),
          Text(
            _title,
            style: Theme.of(context).textTheme.headlineSmall
                ?.copyWith(fontWeight: FontWeight.w800),
          ),
          if (description.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(description, style: Theme.of(context).textTheme.bodyMedium),
          ],
          if (widget.contentType == "Promotion") ...[
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                if (discountValue is num)
                  Chip(label: Text(_discountLabel(content, discountValue))),
                if (code.isNotEmpty) Chip(label: Text("Code: $code")),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _pageBody(BuildContext context) {
    final content = _content ?? const <String, dynamic>{};
    final html = content["content"]?.toString() ?? "";
    final imageMatches =
        RegExp(r"""<img[^>]+src=["']([^"']+)["']""", caseSensitive: false)
            .allMatches(html)
            .map((match) => match.group(1) ?? "")
            .where(
              (src) => src.startsWith("https://") || src.startsWith("http://"),
            );
    final plainText = html
        .replaceAll(
          RegExp(r'<(script|style)[^>]*>[\s\S]*?</\1>', caseSensitive: false),
          " ",
        )
        .replaceAll(
          RegExp(r'<br\s*/?>|</p>|</div>|</li>', caseSensitive: false),
          "\n",
        )
        .replaceAll(RegExp(r'<[^>]+>'), " ")
        .replaceAll("&nbsp;", " ")
        .replaceAll("&amp;", "&")
        .replaceAll("&lt;", "<")
        .replaceAll("&gt;", ">")
        .replaceAll("&quot;", '"')
        .replaceAll("&#39;", "'")
        .replaceAll(RegExp(r'[ \t]+'), " ")
        .trim();
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 28),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (plainText.isNotEmpty)
            Text(plainText, style: Theme.of(context).textTheme.bodyLarge),
          for (final image in imageMatches) ...[
            const SizedBox(height: 14),
            ClipRRect(
              borderRadius: BorderRadius.circular(14),
              child: Image.network(
                image,
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => const SizedBox.shrink(),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _imageFallback(BuildContext context) => ColoredBox(
    color: Theme.of(context).colorScheme.surfaceContainerHighest,
    child: Center(
      child: Icon(
        _icon,
        size: 48,
        color: Theme.of(context).colorScheme.primary,
      ),
    ),
  );

  IconData get _icon => switch (widget.contentType) {
    "Brand" => Icons.sell_outlined,
    "Collection" => Icons.collections_outlined,
    "Promotion" => Icons.local_offer_outlined,
    _ => Icons.article_outlined,
  };
}

class _ContentItemCard extends StatelessWidget {
  const _ContentItemCard({required this.item, this.storeId});

  final Map<String, dynamic> item;
  final String? storeId;

  @override
  Widget build(BuildContext context) {
    final name = item["name"]?.toString() ?? "Item";
    final image = item["image"]?.toString() ?? "";
    final type = item["contentType"]?.toString() ?? "Product";
    final price = item["pricing"] is Map
        ? (item["pricing"] as Map)["promotionalPrice"] ?? item["price"]
        : item["price"];
    final priceText = price is num ? "${price.toStringAsFixed(0)} XAF" : "";
    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => ContentNavigator.open(context, {
          ...item,
          "contentType": type,
        }, storeId: storeId),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: SizedBox.expand(
                child: image.isEmpty
                    ? ColoredBox(
                        color: Theme.of(context)
                            .colorScheme
                            .surfaceContainerHighest,
                        child: Icon(_itemIcon(type)),
                      )
                    : Image.network(
                        image,
                        fit: BoxFit.cover,
                        errorBuilder: (_, _, _) => ColoredBox(
                          color: Theme.of(context)
                              .colorScheme
                              .surfaceContainerHighest,
                          child: Icon(_itemIcon(type)),
                        ),
                      ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 9, 10, 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  if (priceText.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(
                      priceText,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.primary,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

IconData _itemIcon(String type) => switch (type) {
  "Category" => Icons.category_outlined,
  "Brand" => Icons.sell_outlined,
  "Collection" => Icons.collections_outlined,
  "Promotion" => Icons.local_offer_outlined,
  _ => Icons.image_outlined,
};

class _LoadError extends StatelessWidget {
  const _LoadError({required this.message, required this.onRetry});

  final String message;
  final Future<void> Function() onRetry;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(message, textAlign: TextAlign.center),
          const SizedBox(height: 12),
          FilledButton(onPressed: onRetry, child: const Text("Try again")),
        ],
      ),
    ),
  );
}

List<Map<String, dynamic>> _asMaps(dynamic value) => value is List
    ? value
          .whereType<Map>()
          .map((entry) => Map<String, dynamic>.from(entry))
          .toList()
    : [];

Map<String, dynamic>? _findById(List<Map<String, dynamic>> rows, String id) {
  for (final row in rows) {
    if (row["_id"]?.toString() == id) return row;
  }
  return null;
}

Map<String, dynamic> _asProductItem(Map<String, dynamic> product) => {
  ...product,
  "contentType": "Product",
  "image": product["image"] ?? _firstImage(product["images"]),
};

String? _firstImage(dynamic images) =>
    images is List && images.isNotEmpty ? images.first.toString() : null;

String _imageUrl(Map<String, dynamic> content, String type) {
  final value = switch (type) {
    "Brand" => content["logoUrl"] ?? content["imageUrl"] ?? content["image"],
    "Page" => content["featuredImage"] ?? content["image"],
    _ => content["imageUrl"] ?? content["image"],
  };
  if (value is List) return value.isEmpty ? "" : value.first.toString();
  return value?.toString() ?? "";
}

String _withQuery(String path, Map<String, String> query) =>
    query.isEmpty ? path : "$path?${Uri(queryParameters: query).query}";

String _discountLabel(Map<String, dynamic> content, num value) {
  switch (content["calculationType"]?.toString()) {
    case "percentage":
      return "${value.toStringAsFixed(0)}% off";
    case "fixed_amount":
      return "${value.toStringAsFixed(0)} XAF off";
    default:
      return "Special offer";
  }
}
