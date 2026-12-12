import "dart:async";
import "dart:math" as math;

import "package:material_ui/material_ui.dart";

import "../auth_scope.dart";
import "../services/api_client.dart";
import "../widgets/storefront_content.dart";
import "../navigation/content_navigator.dart";
import "product_detail_screen.dart";

class StoreProfileScreen extends StatefulWidget {
  const StoreProfileScreen({super.key, required this.storeIdentifier});

  /// Accepts a store slug, falling back to its ID when no slug is available.
  final String storeIdentifier;

  @override
  State<StoreProfileScreen> createState() => _StoreProfileScreenState();
}

class _StoreProfileScreenState extends State<StoreProfileScreen> {
  final TextEditingController _reviewController = TextEditingController();

  Map<String, dynamic>? _store;
  List<Map<String, dynamic>> _reviews = [];
  List<Map<String, dynamic>> _storeProducts = [];
  List<Map<String, dynamic>> _collections = [];
  List<Map<String, dynamic>> _promotions = [];
  List<Map<String, dynamic>> _placements = [];
  List<Map<String, dynamic>> _reviewableOrders = [];
  String? _orderNumber;
  String? _error;
  bool _loading = true;
  bool _following = false;
  bool _followBusy = false;
  bool _reviewBusy = false;
  int _rating = 5;
  int _page = 1;
  int _totalPages = 1;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void dispose() {
    _reviewController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    if (!mounted) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final raw = await AuthScope.of(context).api.get(
        "/api/stores/${Uri.encodeComponent(widget.storeIdentifier)}?page=$_page&pageSize=10",
      );
      if (!mounted) return;
      if (raw is! Map<String, dynamic>) {
        throw const ApiException("The store response was invalid.");
      }
      final store = raw["store"] is Map<String, dynamic>
          ? raw["store"] as Map<String, dynamic>
          : null;
      final orders =
          (raw["reviewableOrders"] is List
                  ? raw["reviewableOrders"] as List
                  : const <dynamic>[])
              .whereType<Map<String, dynamic>>()
              .toList();
      final reviews =
          (raw["reviews"] is List ? raw["reviews"] as List : const <dynamic>[])
              .whereType<Map<String, dynamic>>()
              .toList();
      final products = _asMaps(raw["products"]);
      final collections = _asMaps(raw["collections"]);
      final promotions = _asMaps(raw["promotions"]);
      var placements = <Map<String, dynamic>>[];
      final storeId = store?["_id"]?.toString();
      if (storeId != null && storeId.isNotEmpty) {
        try {
          final blockRaw = await AuthScope.of(context).api.get(
            "/api/catalog/blocks?location=Store&storeId=${Uri.encodeQueryComponent(storeId)}",
          );
          placements = _asMaps(blockRaw);
        } catch (_) {
          // Keep the public profile available if a placement cannot resolve.
        }
      }
      if (!mounted) return;
      setState(() {
        _store = store;
        _reviews = reviews;
        _storeProducts = products;
        _collections = collections;
        _promotions = promotions;
        _placements = placements;
        _reviewableOrders = orders;
        _following = raw["isFollowing"] == true;
        _totalPages = (int.tryParse(raw["totalPages"]?.toString() ?? "") ?? 1)
            .clamp(1, 100000);
        if (_orderNumber == null ||
            !orders.any((order) => order["orderNumber"] == _orderNumber)) {
          _orderNumber = orders.isEmpty
              ? null
              : orders.first["orderNumber"]?.toString();
          _setReviewFromSelectedOrder();
        }
      });
    } on ApiException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } catch (_) {
      if (mounted) setState(() => _error = "Could not load this store.");
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Map<String, dynamic>? get _selectedOrder {
    for (final order in _reviewableOrders) {
      if (order["orderNumber"]?.toString() == _orderNumber) return order;
    }
    return null;
  }

  void _setReviewFromSelectedOrder() {
    final order = _selectedOrder;
    _rating = (int.tryParse(order?["rating"]?.toString() ?? "") ?? 5).clamp(
      1,
      5,
    );
    _reviewController.text = order?["reviewText"]?.toString() ?? "";
  }

  Future<void> _toggleFollow() async {
    final store = _store;
    if (store == null || _followBusy) return;
    setState(() => _followBusy = true);
    try {
      final storeId = Uri.encodeComponent(store["_id"].toString());
      final raw = _following
          ? await AuthScope.of(context).api
                .delete("/api/stores/$storeId/follow")
          : await AuthScope.of(context).api.post("/api/stores/$storeId/follow");
      if (!mounted) return;
      final data = raw is Map<String, dynamic> ? raw : const {};
      setState(() {
        _following = data["following"] == true;
        _store = {
          ...store,
          "followerCount": data["followerCount"] ?? store["followerCount"],
        };
      });
    } on ApiException catch (error) {
      _showMessage(
        error.statusCode == 401
            ? "Sign in from your profile to follow this store."
            : error.message,
      );
    } catch (_) {
      _showMessage("Could not update your follow. Please try again.");
    } finally {
      if (mounted) setState(() => _followBusy = false);
    }
  }

  Future<void> _submitReview() async {
    final store = _store;
    final orderNumber = _orderNumber;
    if (store == null || orderNumber == null || _reviewBusy) return;
    setState(() => _reviewBusy = true);
    try {
      await AuthScope.of(context).api.post(
        "/api/stores/${Uri.encodeComponent(store["_id"].toString())}/reviews",
        body: {
          "orderNumber": orderNumber,
          "rating": _rating,
          "reviewText": _reviewController.text.trim(),
        },
      );
      if (!mounted) return;
      _showMessage("Your store review is saved.");
      await _load();
    } on ApiException catch (error) {
      _showMessage(
        error.statusCode == 401
            ? "Sign in from your profile to review this store."
            : error.message,
      );
    } catch (_) {
      _showMessage("Could not save your review. Please try again.");
    } finally {
      if (mounted) setState(() => _reviewBusy = false);
    }
  }

  Future<void> _changePage(int page) async {
    if (page < 1 || page > _totalPages || page == _page) return;
    setState(() => _page = page);
    await _load();
  }

  void _showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final store = _store;
    final signedIn = AuthScope.of(context).isAuthenticated;
    return Scaffold(
      appBar: AppBar(
        title: Text(
          store?['businessName']?.toString() ?? "Store profile",
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        actions: [
          IconButton(
            tooltip: "Refresh store profile",
            onPressed: _loading ? null : _load,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: _loading && store == null
          ? const Center(child: CircularProgressIndicator())
          : _error != null && store == null
          ? _errorView()
          : store == null
          ? const Center(child: Text("Store not found."))
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
                children: [
                  if (_loading) const LinearProgressIndicator(minHeight: 2),
                  _storeSummary(store, signedIn),
                  if (_placements.isNotEmpty) ...[
                    for (final placement in _placements) ...[
                      const SizedBox(height: 24),
                      _storePlacementBlock(placement),
                    ],
                  ],
                  if (_promotions.isNotEmpty) ...[
                    const SizedBox(height: 24),
                    _storefrontSection(
                      title: "Store promotions",
                      rows: _promotions,
                      productKey: "products",
                      promotionMode: true,
                    ),
                  ],
                  if (_collections.isNotEmpty) ...[
                    const SizedBox(height: 24),
                    _storefrontSection(
                      title: "Collections",
                      rows: _collections,
                      productKey: "products",
                    ),
                  ],
                  if (_storeProducts.isNotEmpty) ...[
                    const SizedBox(height: 24),
                    _storefrontProducts("Products", _storeProducts),
                  ],
                  const SizedBox(height: 24),
                  _reviewsSection(),
                  const SizedBox(height: 24),
                  _reviewForm(signedIn),
                ],
              ),
            ),
    );
  }

  List<Map<String, dynamic>> _asMaps(dynamic value) => value is List
      ? value.whereType<Map<String, dynamic>>().toList()
      : <Map<String, dynamic>>[];

  Widget _storePlacementBlock(Map<String, dynamic> resolved) {
    final block = resolved["block"];
    final items = _asMaps(resolved["items"]);
    if (block is! Map || items.isEmpty) return const SizedBox.shrink();
    final headingData = _asMap(block["heading"]);
    // The blocks endpoint returns the already-resolved renderer shape rather
    // than the raw persisted presentation object.
    final style = _asMap(block["displayConfig"]);
    final sourceStyle = _asMap(block["sourceStyles"]);
    final common = style;
    final cta = _asMap(block["cta"]);
    final title = headingData["title"]?.toString().trim() ?? "";
    final subtitle = headingData["subtitle"]?.toString() ?? "";
    final display = block["display"]?.toString() ?? "carousel";
    final tabs = _asMaps(resolved["tabs"]);
    final backgroundColor = _colorFromHex(
      common["backgroundColor"]?.toString(),
    );
    final textColor = _colorFromHex(common["textColor"]?.toString());
    final theme = common["theme"]?.toString() ?? "inherit";
    final effectiveBackground =
        backgroundColor ?? (theme == "dark" ? const Color(0xFF171717) : null);
    final effectiveText = textColor ?? (theme == "dark" ? Colors.white : null);
    final gap = (num.tryParse(common["gap"]?.toString() ?? "16") ?? 16)
        .toDouble()
        .clamp(0, 64)
        .toDouble();
    final columns = (int.tryParse(style["columns"]?.toString() ?? "4") ?? 4)
        .clamp(1, 6)
        .toInt();
    final borderless = style["borderless"] == true;
    final rounded = style["rounded"] != false;
    final shadow = style["shadow"] == true;
    final titlePosition = style["titlePosition"]?.toString() ?? "below";
    final imagePosition = style["imagePosition"]?.toString() ?? "center";
    final ratio = contentRatioValue(style["cardRatio"]);
    final cardSize = style["cardSize"]?.toString() ?? "md";
    final cardShape = style["cardShape"]?.toString() ?? "default";
    final cardVariant = sourceStyle["manualCardVariant"]?.toString() ?? "card";
    final showDescription = sourceStyle["manualShowDescription"] != false;
    final countPosition =
        sourceStyle["collectionCountPosition"]?.toString() ?? "subline";
    final showCount = sourceStyle["collectionShowItemCount"] == true;
    final viewport = MediaQuery.sizeOf(context).width;
    final cardWidth = carouselCardWidth(cardSize, viewport);
    final showCta =
        cta["style"] != null &&
        cta["style"] != "none" &&
        (cta["link"]?.toString().isNotEmpty ?? false);
    final headingTitle = showCount && countPosition == "subline"
        ? "$title · ${items.length}"
        : title;

    Widget card(Map<String, dynamic> item, {double? width, String? position}) =>
        StorefrontCard(
          item: item,
          ratio: ratio,
          width: width ?? cardWidth,
          titlePosition: position ?? titlePosition,
          imagePosition: imagePosition,
          borderless: borderless,
          rounded: rounded,
          shadow: shadow,
          textColor: effectiveText,
          showDescription: showDescription,
          circle: cardShape == "circle",
          bare: cardVariant == "bare",
          onTap: () => _openStoreCardItem(item),
        );

    Widget horizontalCards(
      List<Map<String, dynamic>> rows, {
      double? width,
      String? position,
    }) => SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (var i = 0; i < rows.length; i++) ...[
            if (i > 0) SizedBox(width: gap),
            card(rows[i], width: width, position: position),
          ],
        ],
      ),
    );

    Widget body;
    switch (display) {
      case "carousel-tabs":
        body = TabbedContentRail(
          tabs: tabs,
          gap: gap,
          cardWidth: cardWidth,
          cardBuilder: (item) => card(item),
        );
        break;
      case "carousel":
        body = horizontalCards(items);
        break;
      case "slides":
        body = horizontalCards(
          items,
          width: math.min(viewport * .85, 420),
          position: "overlay-bottom",
        );
        break;
      case "list":
        body = Column(
          children: [
            for (final item in items)
              ContentListTile(
                item: item,
                borderless: borderless,
                rounded: rounded,
                shadow: shadow,
                textColor: effectiveText,
                onTap: () => _openStoreCardItem(item),
              ),
          ],
        );
        break;
      case "hero":
        body = LayoutBuilder(
          builder: (context, constraints) {
            final rest = items.skip(1).take(2).toList();
            if (constraints.maxWidth < 1024) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  card(
                    items.first,
                    width: constraints.maxWidth,
                    position: "hidden",
                  ),
                  for (final item in rest) ...[
                    SizedBox(height: gap),
                    card(item, width: constraints.maxWidth),
                  ],
                ],
              );
            }
            final mainWidth = (constraints.maxWidth - gap) * 2 / 3;
            final sideWidth = constraints.maxWidth - gap - mainWidth;
            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: mainWidth,
                  child: card(
                    items.first,
                    width: mainWidth,
                    position: "hidden",
                  ),
                ),
                SizedBox(width: gap),
                SizedBox(
                  width: sideWidth,
                  child: Column(
                    children: [
                      for (var i = 0; i < rest.length; i++) ...[
                        if (i > 0) SizedBox(height: gap),
                        card(rest[i], width: sideWidth),
                      ],
                    ],
                  ),
                ),
              ],
            );
          },
        );
        break;
      case "bento":
        body = LayoutBuilder(
          builder: (context, constraints) {
            final wide = constraints.maxWidth >= 768;
            final gridColumns = wide ? 4 : 2;
            final rowHeight = wide ? 190.0 : 150.0;
            final cellWidth =
                (constraints.maxWidth - gap * (gridColumns - 1)) / gridColumns;
            final featureWidth = cellWidth * 2 + gap;
            final featureHeight = rowHeight * 2 + gap;
            final radius = rounded ? 16.0 : 0.0;
            final rest = items.skip(1).take(4).toList();
            Widget tile(
              Map<String, dynamic> item,
              double width,
              double height,
              bool isFeature,
            ) => StorefrontBentoCard(
              item: item,
              width: width,
              height: height,
              feature: isFeature,
              radius: radius,
              onTap: () => _openStoreCardItem(item),
            );

            if (!wide) {
              return Column(
                children: [
                  tile(items.first, constraints.maxWidth, featureHeight, true),
                  if (rest.isNotEmpty) ...[
                    SizedBox(height: gap),
                    Wrap(
                      spacing: gap,
                      runSpacing: gap,
                      children: [
                        for (final item in rest)
                          tile(item, cellWidth, rowHeight, false),
                      ],
                    ),
                  ],
                ],
              );
            }

            final sideWidth = constraints.maxWidth - featureWidth - gap;
            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                tile(items.first, featureWidth, featureHeight, true),
                SizedBox(width: gap),
                SizedBox(
                  width: sideWidth,
                  child: Column(
                    children: [
                      Row(
                        children: [
                          for (var i = 0; i < rest.length && i < 2; i++) ...[
                            if (i > 0) SizedBox(width: gap),
                            tile(rest[i], cellWidth, rowHeight, false),
                          ],
                        ],
                      ),
                      if (rest.length > 2) ...[
                        SizedBox(height: gap),
                        Row(
                          children: [
                            for (var i = 2; i < rest.length && i < 4; i++) ...[
                              if (i > 2) SizedBox(width: gap),
                              tile(rest[i], cellWidth, rowHeight, false),
                            ],
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            );
          },
        );
        break;
      case "masonry":
        body = LayoutBuilder(
          builder: (context, constraints) {
            final masonryColumns = masonryColumnCount(constraints.maxWidth);
            final columnCount = math.min(masonryColumns, items.length);
            final itemWidth =
                (constraints.maxWidth - gap * (columnCount - 1)) / columnCount;
            final perColumn = (items.length / columnCount).ceil();
            final buckets = List.generate(
              columnCount,
              (_) => <Map<String, dynamic>>[],
            );
            for (var index = 0; index < items.length; index++) {
              final bucket = math.min(index ~/ perColumn, columnCount - 1);
              buckets[bucket].add(items[index]);
            }
            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (var column = 0; column < columnCount; column++) ...[
                  if (column > 0) SizedBox(width: gap),
                  Expanded(
                    child: Column(
                      children: [
                        for (var i = 0; i < buckets[column].length; i++) ...[
                          if (i > 0) SizedBox(height: gap),
                          card(buckets[column][i], width: itemWidth),
                        ],
                      ],
                    ),
                  ),
                ],
              ],
            );
          },
        );
        break;
      case "grid":
      default:
        body = LayoutBuilder(
          builder: (context, constraints) {
            final gridColumns = responsiveGridColumns(
              columns,
              constraints.maxWidth,
            );
            final itemWidth =
                (constraints.maxWidth - gap * (gridColumns - 1)) / gridColumns;
            return Wrap(
              spacing: gap,
              runSpacing: gap,
              children: [
                for (final item in items) card(item, width: itemWidth),
              ],
            );
          },
        );
        break;
    }

    final horizontal =
        display == "carousel" ||
        display == "carousel-tabs" ||
        display == "slides";
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 0),
      decoration: BoxDecoration(
        color: effectiveBackground,
        borderRadius: BorderRadius.circular(rounded ? 16 : 0),
      ),
      child: Padding(
        padding: EdgeInsets.symmetric(
          vertical: 8,
          horizontal: horizontal ? 0 : 12,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if ((headingData["showHeading"] != false &&
                    headingTitle.isNotEmpty) ||
                showCta)
              Padding(
                padding: EdgeInsets.fromLTRB(
                  horizontal ? 12 : 0,
                  0,
                  horizontal ? 12 : 0,
                  12,
                ),
                child: ContentSectionHeading(
                  title: headingTitle,
                  subtitle: subtitle,
                  showTitle: headingData["showHeading"] != false,
                  ctaStyle: cta["style"]?.toString() ?? "none",
                  ctaLabel: cta["text"]?.toString().isNotEmpty == true
                      ? cta["text"].toString()
                      : "Explore",
                  showCta: showCta,
                  onCta: () => _openStoreLink(cta["link"].toString()),
                  extra: showCount && countPosition == "badge"
                      ? Chip(
                          label: Text("${items.length}"),
                          visualDensity: VisualDensity.compact,
                        )
                      : null,
                  textColor: effectiveText,
                ),
              ),
            body,
          ],
        ),
      ),
    );
  }

  Map<String, dynamic> _asMap(dynamic value) =>
      value is Map ? Map<String, dynamic>.from(value) : <String, dynamic>{};

  Color? _colorFromHex(String? value) {
    if (value == null || value.trim().isEmpty) return null;
    final hex = value.replaceAll('#', '').trim();
    if (!RegExp(r'^[0-9a-fA-F]{6}([0-9a-fA-F]{2})?$').hasMatch(hex)) {
      return null;
    }
    final normalized = hex.length == 6 ? 'FF$hex' : hex;
    return Color(int.parse(normalized, radix: 16));
  }

  Future<void> _openStoreLink(String value) async {
    await ContentNavigator.openHref(
      context,
      value,
      storeId: _store?["_id"]?.toString(),
    );
  }

  Map<String, dynamic> _storefrontCardItem(Map<String, dynamic> item) {
    final promotion = item["promotion"];
    if (promotion is Map) {
      final label = promotion["label"]?.toString().trim() ?? "";
      final currentBadge = item["badge"]?.toString().trim() ?? "";
      if (label.isNotEmpty && currentBadge.isEmpty) {
        return {...item, "badge": label};
      }
    }
    return item;
  }

  Widget _storefrontRailCard(
    Map<String, dynamic> item, {
    required double width,
  }) {
    final cardItem = _storefrontCardItem(item);
    return StorefrontCard(
      item: cardItem,
      ratio: 1,
      width: width,
      onTap: () => _openStoreCardItem(cardItem),
    );
  }

  Widget _storefrontRail(List<Map<String, dynamic>> products) {
    final cardWidth = carouselCardWidth("md", MediaQuery.sizeOf(context).width);
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (var i = 0; i < products.length; i++) ...[
            if (i > 0) const SizedBox(width: 10),
            _storefrontRailCard(products[i], width: cardWidth),
          ],
        ],
      ),
    );
  }

  Widget _storefrontSection({
    required String title,
    required List<Map<String, dynamic>> rows,
    required String productKey,
    bool promotionMode = false,
  }) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        title,
        style: Theme.of(context).textTheme.titleLarge
            ?.copyWith(fontWeight: FontWeight.w800),
      ),
      const SizedBox(height: 12),
      ...rows.map((row) {
        final products = _asMaps(row[productKey]);
        if (products.isEmpty) return const SizedBox.shrink();
        return Padding(
          padding: const EdgeInsets.only(bottom: 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      row["name"]?.toString() ?? "Store selection",
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  if (promotionMode &&
                      (row["label"]?.toString().isNotEmpty ?? false))
                    DecoratedBox(
                      decoration: BoxDecoration(
                        color: Theme.of(context).colorScheme.primaryContainer,
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 5,
                        ),
                        child: Text(
                          row["label"].toString(),
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.primary,
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              if ((row["description"]?.toString() ?? "").isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    row["description"].toString(),
                    style: Theme.of(context).textTheme.bodyMedium
                        ?.copyWith(fontSize: 12.5),
                  ),
                ),
              const SizedBox(height: 9),
              _storefrontRail(products),
            ],
          ),
        );
      }),
    ],
  );

  Widget _storefrontProducts(
    String title,
    List<Map<String, dynamic>> products,
  ) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        title,
        style: Theme.of(context).textTheme.titleLarge
            ?.copyWith(fontWeight: FontWeight.w800),
      ),
      const SizedBox(height: 12),
      _storefrontRail(products),
    ],
  );

  void _openStoreCardItem(Map<String, dynamic> item) {
    if (item["contentType"] == null || item["contentType"] == "Product") {
      _openProduct(item);
    } else {
      _openContentItem(item);
    }
  }

  void _openContentItem(Map<String, dynamic> item) {
    unawaited(
      ContentNavigator.open(context, item, storeId: _store?["_id"]?.toString()),
    );
  }

  void _openProduct(Map<String, dynamic> product) {
    final id = product['_id']?.toString();
    if (id == null || id.isEmpty) return;
    final storeId = _store?['_id']?.toString();
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ProductDetailScreen(
          productId: id,
          storeId: storeId == null || storeId.isEmpty ? null : storeId,
        ),
      ),
    );
  }

  Widget _errorView() => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.store_mall_directory_outlined, size: 42),
          const SizedBox(height: 12),
          Text(
            _error ?? "Could not load this store.",
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: _load,
            icon: const Icon(Icons.refresh),
            label: const Text("Try again"),
          ),
        ],
      ),
    ),
  );

  Widget _storeSummary(Map<String, dynamic> store, bool signedIn) {
    final average =
        double.tryParse(store["ratingAverage"]?.toString() ?? "") ?? 0;
    final reviewCount =
        int.tryParse(store["ratingCount"]?.toString() ?? "") ?? 0;
    final followerCount =
        int.tryParse(store["followerCount"]?.toString() ?? "") ?? 0;
    final createdAt = DateTime.tryParse(store["createdAt"]?.toString() ?? "")
        ?.toLocal();
    final regions = store["deliveryRegions"] is List
        ? (store["deliveryRegions"] as List)
              .map((value) => value.toString())
              .toList()
        : <String>[];
    return Card(
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                CircleAvatar(
                  radius: 27,
                  backgroundColor: Theme.of(context)
                      .colorScheme
                      .primaryContainer,
                  child: Icon(
                    Icons.storefront_outlined,
                    color: Theme.of(context).colorScheme.primary,
                    size: 27,
                  ),
                ),
                const SizedBox(width: 13),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        store["businessName"]?.toString() ?? "Store",
                        style: Theme.of(context).textTheme.titleLarge
                            ?.copyWith(fontWeight: FontWeight.w800),
                      ),
                      if (createdAt != null)
                        Text(
                          "On Novaorizon since ${_dateLabel(createdAt)}",
                          style: Theme.of(context).textTheme.bodySmall
                              ?.copyWith(fontSize: 12.5),
                        ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 17),
            Wrap(
              spacing: 18,
              runSpacing: 8,
              children: [
                _metric(
                  Icons.star_rounded,
                  average > 0 ? average.toStringAsFixed(1) : "New",
                  reviewCount == 1 ? "review" : "reviews",
                ),
                _metric(
                  Icons.people_outline,
                  "$followerCount",
                  followerCount == 1 ? "follower" : "followers",
                ),
              ],
            ),
            if (regions.isNotEmpty) ...[
              const SizedBox(height: 13),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(Icons.local_shipping_outlined, size: 18),
                  const SizedBox(width: 8),
                  Expanded(child: Text("Delivers to ${regions.join(", ")}")),
                ],
              ),
            ],
            const SizedBox(height: 16),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: _followBusy ? null : _toggleFollow,
                icon: Icon(_following ? Icons.favorite : Icons.favorite_border),
                label: Text(
                  _followBusy
                      ? "Saving..."
                      : _following
                      ? "Following store"
                      : "Follow store",
                ),
              ),
            ),
            if (!signedIn)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  "Sign in from your profile to follow stores and write reviews.",
                  style: Theme.of(context).textTheme.bodySmall
                      ?.copyWith(fontSize: 12.5),
                  textAlign: TextAlign.center,
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _metric(IconData icon, String value, String label) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Icon(icon, size: 18, color: Theme.of(context).colorScheme.primary),
      const SizedBox(width: 5),
      Text(value, style: const TextStyle(fontWeight: FontWeight.w800)),
      const SizedBox(width: 4),
      Text(
        label,
        style: Theme.of(context).textTheme.bodySmall?.copyWith(fontSize: 12.5),
      ),
    ],
  );

  Widget _reviewsSection() => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Row(
        children: [
          Expanded(
            child: Text(
              "Store reviews",
              style: Theme.of(context).textTheme.titleLarge
                  ?.copyWith(fontWeight: FontWeight.w800),
            ),
          ),
          Text("${_store?["ratingCount"] ?? 0}"),
        ],
      ),
      const SizedBox(height: 10),
      if (_reviews.isEmpty)
        Card(
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Row(
              children: [
                Icon(
                  Icons.rate_review_outlined,
                  color: Theme.of(context).colorScheme.primary,
                ),
                const SizedBox(width: 12),
                const Expanded(
                  child: Text(
                    "No store reviews yet. Reviews are available after a completed delivery.",
                  ),
                ),
              ],
            ),
          ),
        )
      else
        ..._reviews.map(_reviewCard),
      if (_totalPages > 1)
        Padding(
          padding: const EdgeInsets.only(top: 12),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              IconButton(
                onPressed: _page > 1 ? () => _changePage(_page - 1) : null,
                icon: const Icon(Icons.chevron_left),
              ),
              Text("Page $_page of $_totalPages"),
              IconButton(
                onPressed: _page < _totalPages
                    ? () => _changePage(_page + 1)
                    : null,
                icon: const Icon(Icons.chevron_right),
              ),
            ],
          ),
        ),
    ],
  );

  Widget _reviewCard(Map<String, dynamic> review) {
    final rating = (int.tryParse(review["rating"]?.toString() ?? "") ?? 0)
        .clamp(0, 5);
    final createdAt = DateTime.tryParse(review["createdAt"]?.toString() ?? "")
        ?.toLocal();
    return Card(
      margin: const EdgeInsets.only(bottom: 9),
      child: Padding(
        padding: const EdgeInsets.all(15),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    review["userName"]?.toString() ?? "Customer",
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
                _stars(rating),
              ],
            ),
            const SizedBox(height: 3),
            Text(
              "${createdAt == null ? "Customer review" : _dateLabel(createdAt)} · Verified delivery",
              style: Theme.of(context).textTheme.bodySmall,
            ),
            if ((review["reviewText"]?.toString() ?? "").trim().isNotEmpty) ...[
              const SizedBox(height: 10),
              Text(review["reviewText"].toString()),
            ],
          ],
        ),
      ),
    );
  }

  Widget _reviewForm(bool signedIn) {
    final order = _selectedOrder;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              "Rate this store",
              style: Theme.of(context).textTheme.titleMedium
                  ?.copyWith(fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 4),
            Text(
              "Store feedback is separate from product reviews and follows a completed delivery.",
              style: Theme.of(context).textTheme.bodySmall,
            ),
            if (!signedIn || _reviewableOrders.isEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 14),
                child: Text(
                  signedIn
                      ? "A review form will be available after a store delivery is complete."
                      : "Sign in and complete a delivery from this store to leave a verified review.",
                ),
              )
            else ...[
              const SizedBox(height: 14),
              DropdownButtonFormField<String>(
                initialValue: _orderNumber,
                decoration: const InputDecoration(
                  labelText: "Delivered order",
                  border: OutlineInputBorder(),
                ),
                items: _reviewableOrders
                    .map(
                      (order) => DropdownMenuItem<String>(
                        value: order["orderNumber"]?.toString(),
                        child: Text(
                          "${order["orderNumber"]}${order["reviewed"] == true ? " · update review" : " · not reviewed"}",
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    )
                    .toList(),
                onChanged: (value) {
                  setState(() {
                    _orderNumber = value;
                    _setReviewFromSelectedOrder();
                  });
                },
              ),
              const SizedBox(height: 8),
              Row(
                children: List.generate(
                  5,
                  (index) => IconButton(
                    visualDensity: VisualDensity.compact,
                    tooltip: "${index + 1} stars",
                    onPressed: () => setState(() => _rating = index + 1),
                    icon: Icon(
                      index < _rating
                          ? Icons.star_rounded
                          : Icons.star_outline_rounded,
                      color: index < _rating
                          ? const Color(0xFFF4B740)
                          : Theme.of(context).colorScheme.outlineVariant,
                      size: 29,
                    ),
                  ),
                ),
              ),
              TextField(
                controller: _reviewController,
                maxLength: 1000,
                minLines: 3,
                maxLines: 5,
                decoration: const InputDecoration(
                  hintText: "How was your experience with this store?",
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 10),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: _reviewBusy || _orderNumber == null
                      ? null
                      : _submitReview,
                  icon: Icon(
                    order?["reviewed"] == true
                        ? Icons.edit_outlined
                        : Icons.send_outlined,
                  ),
                  label: Text(
                    _reviewBusy
                        ? "Saving..."
                        : order?["reviewed"] == true
                        ? "Update review"
                        : "Submit review",
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _stars(int rating) => Row(
    mainAxisSize: MainAxisSize.min,
    children: List.generate(
      5,
      (index) => Icon(
        index < rating ? Icons.star_rounded : Icons.star_outline_rounded,
        size: 16,
        color: const Color(0xFFF4B740),
      ),
    ),
  );

  String _dateLabel(DateTime date) =>
      "${_month(date.month)} ${date.day}, ${date.year}";

  String _month(int month) => const [
    "Jan",
    "Feb",
    "Mar",
    "Apr",
    "May",
    "Jun",
    "Jul",
    "Aug",
    "Sep",
    "Oct",
    "Nov",
    "Dec",
  ][month - 1];
}
