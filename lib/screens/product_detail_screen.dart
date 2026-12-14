import "dart:convert";

import "package:flutter/services.dart";
import "package:material_ui/material_ui.dart";

import "../auth_scope.dart";
import "../cart_scope.dart";
import "../config.dart";
import "../i18n/i18n.dart";
import "../services/api_client.dart";
import "../services/app_settings.dart";
import "checkout_screen.dart";
import "store_profile_screen.dart";

class ProductDetailScreen extends StatefulWidget {
  const ProductDetailScreen({super.key, required this.productId, this.storeId});

  final String productId;
  final String? storeId;

  @override
  State<ProductDetailScreen> createState() => _ProductDetailScreenState();
}

class _ProductDetailScreenState extends State<ProductDetailScreen> {
  final ApiClient _api = ApiClient();
  final PageController _pageController = PageController();
  final ScrollController _detailsScrollController = ScrollController();
  final GlobalKey _detailsSectionKey = GlobalKey();
  final GlobalKey _descriptionSectionKey = GlobalKey();
  final GlobalKey _relatedSectionKey = GlobalKey();
  final GlobalKey _reviewsSectionKey = GlobalKey();
  static const double _galleryHeight = 420;
  static const double _galleryOverlap = 28;

  bool _loading = true;
  String? _error;
  Map<String, dynamic>? _product;
  final Map<String, String> _selected = {};
  int _imageIndex = 0;
  bool _wishlisted = false;
  bool _wishlistBusy = false;
  bool _descriptionExpanded = false;
  bool _showSectionTitle = false;
  String _activeSection = "Details";
  String? _selectedSpecGroup;
  String? _selectedSellerListingId;
  int _quantity = 1;
  int _visibleReviews = 3;
  List<Map<String, dynamic>> _attributes = [];
  List<Map<String, dynamic>> _related = [];
  String? _carrierName;
  String? _deliveryTime;
  String? _shippingAddressLabel;
  String _locale = "en";
  bool _loadStarted = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _locale = normalizeLocale(AppSettingsScope.of(context).language);
    if (!_loadStarted) {
      _loadStarted = true;
      _load();
    }
  }

  @override
  void dispose() {
    _pageController.dispose();
    _detailsScrollController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final path = "/api/catalog/products/${widget.productId}";
      final storeId = widget.storeId;
      final query = <String, String>{'locale': _locale};
      if (storeId != null && storeId.isNotEmpty) {
        query['storeId'] = storeId;
      }
      final raw = await _api.get(
        "$path?${Uri(queryParameters: query).query}",
      );
      if (!mounted) return;
      setState(() {
        _product = raw is Map<String, dynamic> ? raw : null;
        _loading = false;
      });
      _seedSelection();
      _loadWishlist();
      _loadAttributes();
      _loadRelated();
      _loadShipping();
    } on ApiException catch (e) {
      if (mounted) {
        setState(() {
          _error = e.message;
          _loading = false;
        });
      }
    }
  }

  Future<void> _loadAttributes() async {
    final rawCategory = _product?["categoryId"];
    final categoryId = rawCategory is Map
        ? rawCategory["_id"]?.toString()
        : rawCategory?.toString();
    if (categoryId == null || categoryId.isEmpty) return;
    try {
      final raw = await _api.get(
        "/api/catalog/categories/${Uri.encodeComponent(categoryId)}/attribute-sets",
      );
      if (!mounted) return;
      final attrs = <Map<String, dynamic>>[];
      final seen = <String>{};
      void walk(List<dynamic> groups, String setCode) {
        for (final group in groups.whereType<Map<String, dynamic>>()) {
          final groupName = group["name"]?.toString().trim();
          for (final attr
              in (group["attributes"] is List
                      ? group["attributes"] as List
                      : const [])
                  .whereType<Map<String, dynamic>>()) {
            final code = attr["code"]?.toString() ?? "";
            if (code.isEmpty || !seen.add(code)) continue;
            attrs.add({
              "code": code,
              "name": attr["name"]?.toString() ?? code,
              "isHighlight": attr["isHighlight"] == true,
              "isVariant": attr["isVariant"] == true,
              "group": (groupName == null || groupName.isEmpty)
                  ? "General"
                  : groupName,
              "set": setCode,
            });
          }
          if (group["children"] is List) {
            walk(group["children"] as List, setCode);
          }
        }
      }

      if (raw is List) {
        for (final set in raw.whereType<Map<String, dynamic>>()) {
          final setCode = (set["code"] ?? "").toString().toLowerCase();
          for (final group
              in (set["groups"] is List ? set["groups"] as List : const [])
                  .whereType<Map<String, dynamic>>()) {
            walk([group], setCode);
          }
        }
      }
      setState(() => _attributes = attrs);
    } catch (_) {
      // Attribute details are optional.
    }
  }

  Future<void> _loadShipping() async {
    try {
      final raw = await _api.get("/api/catalog/carriers");
      if (!mounted || raw is! List) return;
      final carriers = raw.whereType<Map<String, dynamic>>().toList();
      if (carriers.isEmpty) return;
      final user = AuthScope.of(context).user;
      final addressData = user == null
          ? null
          : await AuthScope.of(context).api.get("/api/addresses");
      final addresses = addressData is List
          ? addressData.whereType<Map<String, dynamic>>().toList()
          : <Map<String, dynamic>>[];
      final address = addresses.isEmpty ? null : addresses.first;
      final addressParts =
          [address?["city"], address?["state"], address?["country"]]
              .where(
                (part) => part != null && part.toString().trim().isNotEmpty,
              )
              .map((part) => part.toString().trim())
              .toList();
      final addressLabel = addressParts.isEmpty
          ? null
          : addressParts.join(", ");
      final productCarrier = _product?["carrier"];
      String carrierId(dynamic value) => value is Map
          ? (value["_id"] ?? value["id"] ?? "").toString()
          : value?.toString() ?? "";
      final ids = productCarrier is List
          ? productCarrier.map(carrierId).where((id) => id.isNotEmpty).toList()
          : productCarrier == null
          ? <String>[]
          : [carrierId(productCarrier)];
      final eligible = carriers.where(
        (c) => ids.isEmpty || ids.contains(c["_id"]?.toString()),
      );
      Map<String, dynamic>? carrier;
      Map<String, dynamic>? region;
      if (addressParts.isNotEmpty) {
        for (final candidate in eligible) {
          final regions = candidate["regionsServed"];
          if (regions is! List) continue;
          for (final candidateRegion
              in regions.whereType<Map<String, dynamic>>()) {
            final regionName = (candidateRegion["region"] ?? "")
                .toString()
                .trim()
                .toLowerCase();
            if (regionName.isEmpty) continue;
            final servesAddress = addressParts.any((part) {
              final normalized = part.toLowerCase();
              return normalized.contains(regionName) ||
                  regionName.contains(normalized);
            });
            if (servesAddress) {
              carrier = candidate;
              region = candidateRegion;
              break;
            }
          }
          if (carrier != null) break;
        }
      }
      setState(() {
        _carrierName = carrier?["name"]?.toString();
        _deliveryTime = region?["averageDeliveryTime"]?.toString();
        _shippingAddressLabel = addressLabel;
      });
    } catch (_) {
      // Shipping info is optional.
    }
  }

  Future<void> _loadRelated() async {
    try {
      final raw = await _api.get(
        "/api/catalog/products/${widget.productId}/related?limit=8&locale=$_locale",
      );
      if (!mounted) return;
      setState(() {
        _related = raw is List
            ? raw
                  .whereType<Map<String, dynamic>>()
                  .where((item) => item["_id"]?.toString() != widget.productId)
                  .toList()
            : [];
      });
    } catch (_) {
      // Related products are optional.
    }
  }

  Future<void> _loadWishlist() async {
    final user = AuthScope.of(context).user;
    if (user == null) return;
    try {
      final raw = await AuthScope.of(context).api
          .get("/api/wishlist/${widget.productId}");
      if (!mounted) return;
      setState(() {
        _wishlisted = raw is Map<String, dynamic> && raw["wishlisted"] == true;
      });
    } catch (_) {
      // Wishlist status is non-critical.
    }
  }

  Future<void> _toggleWishlist() async {
    final auth = AuthScope.of(context);
    if (auth.user == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text("Sign in to use your wishlist.")),
      );
      return;
    }
    setState(() => _wishlistBusy = true);
    try {
      if (_wishlisted) {
        await auth.api.delete("/api/wishlist/${widget.productId}");
      } else {
        await auth.api.post("/api/wishlist/${widget.productId}");
      }
      if (mounted) setState(() => _wishlisted = !_wishlisted);
    } on ApiException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.message)));
      }
    } finally {
      if (mounted) setState(() => _wishlistBusy = false);
    }
  }

  List<String> get _themeKeys {
    final product = _product;
    if (product == null) return [];
    final declared = product["variantThemes"];
    if (declared is List && declared.isNotEmpty) {
      return declared.map((e) => e.toString()).toList();
    }
    final variants = _variants;
    if (variants.isEmpty) return [];
    return variants.first.keys
        .where((key) => !_reserved.contains(key))
        .toList();
  }

  List<Map<String, dynamic>> get _variants {
    final variants = _product?["variants"];
    return variants is List
        ? variants.whereType<Map<String, dynamic>>().toList()
        : [];
  }

  static const _reserved = {
    "variantId",
    "_id",
    "sku",
    "price",
    "listPrice",
    "quantity",
    "reserved",
    "images",
    "image",
    "lowStockThreshold",
    "value",
  };

  void _seedSelection() {
    final variants = _variants;
    if (variants.isNotEmpty) {
      final first = variants.first;
      for (final key in _themeKeys) {
        final value = first[key];
        if (value != null && value.toString().isNotEmpty) {
          _selected[key] = value.toString();
        }
      }
    }
    _syncSelectedStore();
    setState(() {});
  }

  List<Map<String, dynamic>> get _sellerOffers {
    final variantOffers = _matchedVariant?["sellerOffers"];
    final productOffers = _product?["sellerOffers"];
    final hasVariants = _product?["hasVariants"] == true;
    final raw = hasVariants ? variantOffers : productOffers;
    if (raw is! List) return [];
    final offers = raw.whereType<Map<String, dynamic>>().toList();
    offers.sort((a, b) {
      final aAvailable = _num(a["availableQuantity"]) > 0;
      final bAvailable = _num(b["availableQuantity"]) > 0;
      if (aAvailable != bAvailable) return aAvailable ? -1 : 1;
      return _num(a["price"]).compareTo(_num(b["price"]));
    });
    return offers;
  }

  String? _listingIdForOffer(Map<String, dynamic> offer) {
    final value = offer["sellerListingId"] ?? offer["_id"];
    final id = value?.toString();
    return id == null || id.isEmpty ? null : id;
  }

  void _syncSelectedStore() {
    final offers = _sellerOffers;
    if (offers.isEmpty) {
      _selectedSellerListingId = null;
      return;
    }
    for (final offer in offers) {
      if (_listingIdForOffer(offer) == _selectedSellerListingId &&
          _num(offer["availableQuantity"]) > 0) {
        return;
      }
    }
    final preferred =
        (_matchedVariant?["sellerListingId"] ?? _product?["sellerListingId"])
            ?.toString();
    Map<String, dynamic>? preferredOffer;
    for (final offer in offers) {
      if (_listingIdForOffer(offer) == preferred) {
        preferredOffer = offer;
        break;
      }
    }
    _selectedSellerListingId =
        preferredOffer != null && _num(preferredOffer["availableQuantity"]) > 0
        ? preferred
        : _listingIdForOffer(offers.first);
  }

  Map<String, dynamic>? get _selectedSellerOffer {
    final offers = _sellerOffers;
    if (offers.isEmpty) return null;
    for (final offer in offers) {
      if (_listingIdForOffer(offer) == _selectedSellerListingId) return offer;
    }
    return offers.first;
  }

  void _selectStoreOffer(Map<String, dynamic> offer) {
    final listingId = _listingIdForOffer(offer);
    if (listingId == null) return;
    setState(() {
      _selectedSellerListingId = listingId;
      final remaining = _remainingToAdd;
      _quantity = remaining > 0 ? _quantity.clamp(1, remaining).toInt() : 1;
    });
  }

  Map<String, dynamic>? get _matchedVariant {
    final variants = _variants;
    if (variants.isEmpty) return null;
    for (final variant in variants) {
      var ok = true;
      for (final key in _themeKeys) {
        final selected = _selected[key];
        if (selected != null && variant[key]?.toString() != selected) {
          ok = false;
          break;
        }
      }
      if (ok) return variant;
    }
    return null;
  }

  String? _valueFor(Map<String, dynamic> attr) {
    final code = attr["code"]?.toString() ?? "";
    if (code.isEmpty) return null;
    final variant = _matchedVariant;
    if (variant != null && variant[code] != null) {
      final value = variant[code];
      if (value.toString().isNotEmpty) return _displayValue(value);
    }
    if (attr["isVariant"] == true) {
      final selected = _selected[code];
      if (selected != null && selected.isNotEmpty) return selected;
    }
    final product = _product;
    if (product != null) {
      if (product[code] != null) return _displayValue(product[code]);
      for (final entry in product.entries) {
        if (entry.key.toLowerCase() == code.toLowerCase()) {
          return _displayValue(entry.value);
        }
      }
    }
    return null;
  }

  List<Map<String, String>> get _keyFeatures {
    final out = <Map<String, String>>[];
    for (final attr in _attributes) {
      if (attr["isHighlight"] != true) continue;
      final value = _valueFor(attr);
      if (value == null || value.isEmpty) continue;
      out.add({"label": attr["name"]?.toString() ?? "", "value": value});
    }
    return out;
  }

  List<Map<String, dynamic>> get _reviews {
    final raw = _product?["reviewsRatings"];
    return raw is List
        ? raw.whereType<Map<String, dynamic>>().toList()
        : <Map<String, dynamic>>[];
  }

  List<Map<String, String>> get _specifications {
    const skip = {
      "images",
      "image",
      "mainimage",
      "variants",
      "variantthemes",
      "variantvalues",
      "shortdescription",
      "description",
      "name",
      "categoryid",
      "brand",
      "status",
      "slug",
      "stats",
      "pricing",
      "promotions",
      "offers",
      "offerids",
    };
    final out = <Map<String, String>>[];
    for (final attr in _attributes) {
      if ((attr["set"]?.toString() ?? "") != "specifications") continue;
      final code = attr["code"]?.toString() ?? "";
      if (skip.contains(code.toLowerCase())) continue;
      if (attr["isHighlight"] == true) continue;
      final value = _valueFor(attr);
      if (value == null || value.isEmpty) continue;
      out.add({
        "label": attr["name"]?.toString() ?? code,
        "value": value,
        "group": attr["group"]?.toString() ?? "General",
      });
    }
    return out;
  }

  num get _listPrice {
    final value = _num(_matchedVariant?["listPrice"]);
    return value > _price ? value : _num(_product?["listPrice"]);
  }

  double get _ratingAverage => _num(_product?["ratingAverage"]).toDouble();

  int get _ratingCount => _num(_product?["ratingCount"]).toInt();

  int get _soldCount =>
      _num(_product?["stats"] is Map ? _product!["stats"]["purchases"] : 0)
          .toInt();

  List<String> get _images {
    final variantImages = _matchedVariant?["images"];
    final baseImages = _product?["images"];
    final out = <String>[];
    if (variantImages is List) {
      out.addAll(
        variantImages.map((e) => e.toString()).where((e) => e.isNotEmpty),
      );
    }
    if (baseImages is List) {
      for (final image in baseImages) {
        final value = image.toString();
        if (value.isNotEmpty && !out.contains(value)) out.add(value);
      }
    }
    return out;
  }

  num get _price {
    final sellerPrice = _num(_selectedSellerOffer?["price"]);
    if (sellerPrice > 0) return sellerPrice;
    final variantPrice = _matchedVariant?["price"];
    final value = _num(variantPrice);
    return value > 0 ? value : _num(_product?["price"]);
  }

  int get _available {
    final selectedOffer = _selectedSellerOffer;
    if (selectedOffer != null) {
      return _num(selectedOffer["availableQuantity"])
          .toInt()
          .clamp(0, 9999)
          .toInt();
    }
    final variant = _matchedVariant;
    final quantity = _num(variant?["quantity"] ?? _product?["quantity"])
        .toInt();
    final reserved = _num(variant?["reserved"] ?? _product?["reserved"])
        .toInt();
    return (quantity - reserved).clamp(0, 9999).toInt();
  }

  int get _inCartQuantity {
    final variant = _variantId;
    return CartScope.of(context).items
        .where(
          (item) =>
              item.productId == widget.productId &&
              item.variant == variant &&
              (_selectedSellerListingId == null ||
                  item.sellerListingId == _selectedSellerListingId),
        )
        .fold(0, (total, item) => total + item.quantity);
  }

  int get _remainingToAdd =>
      (_available - _inCartQuantity).clamp(0, 9999).toInt();

  Widget _galleryOverlayButton({
    required IconData icon,
    required String tooltip,
    required VoidCallback? onPressed,
    Color? iconColor,
  }) {
    return SizedBox(
      width: 40,
      height: 40,
      child: Material(
        color: _showSectionTitle
            ? Theme.of(context).colorScheme.surfaceContainerHighest
            : Colors.black.withValues(alpha: 0.36),
        shape: const CircleBorder(),
        child: IconButton(
          tooltip: tooltip,
          onPressed: onPressed,
          icon: Icon(icon),
          color:
              iconColor ??
              (_showSectionTitle
                  ? Theme.of(context).colorScheme.onSurface
                  : Colors.white),
          padding: EdgeInsets.zero,
          splashRadius: 20,
          constraints: const BoxConstraints.tightFor(width: 40, height: 40),
        ),
      ),
    );
  }

  bool _handleDetailsScroll(ScrollNotification notification) {
    if (notification.metrics.axis != Axis.vertical) return false;

    final showTitle = notification.metrics.pixels > 24;
    final pinLine = MediaQuery.paddingOf(context).top + kToolbarHeight + 8;
    var active = "Details";
    final sections = <(GlobalKey, String, bool)>[
      (_detailsSectionKey, "Details", true),
      (
        _descriptionSectionKey,
        "Description",
        (_product?["description"]?.toString() ?? "").isNotEmpty,
      ),
      (_relatedSectionKey, "Related", _related.isNotEmpty),
      (_reviewsSectionKey, "Reviews", true),
    ];
    for (final (key, label, enabled) in sections) {
      if (!enabled) continue;
      final renderObject = key.currentContext?.findRenderObject();
      if (renderObject is RenderBox &&
          renderObject.localToGlobal(Offset.zero).dy <= pinLine) {
        active = label;
      }
    }

    if (_showSectionTitle != showTitle || _activeSection != active) {
      setState(() {
        _showSectionTitle = showTitle;
        _activeSection = active;
      });
    }
    return false;
  }

  Widget _sectionNavigation() {
    final sections = <(GlobalKey, String, bool)>[
      (_detailsSectionKey, "Details", true),
      (
        _descriptionSectionKey,
        "Description",
        (_product?["description"]?.toString() ?? "").isNotEmpty,
      ),
      (_relatedSectionKey, "Related", _related.isNotEmpty),
      (_reviewsSectionKey, "Reviews", true),
    ];
    final activeIndex = sections.indexWhere(
      (section) => section.$2 == _activeSection,
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        final visibleCount = constraints.maxWidth < 300 ? 3 : sections.length;
        final start = visibleCount == sections.length
            ? 0
            : (activeIndex - 1).clamp(0, sections.length - visibleCount);
        final visibleSections = sections
            .skip(start)
            .take(visibleCount)
            .toList();
        return Row(
          children: [
            for (final (key, label, enabled) in visibleSections)
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 2),
                  child: Material(
                    color: Colors.transparent,
                    child: InkWell(
                      borderRadius: BorderRadius.circular(12),
                      onTap: enabled ? () => _scrollToSection(key) : null,
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 160),
                        height: 36,
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        decoration: BoxDecoration(
                          color: _activeSection == label
                              ? Theme.of(context).colorScheme.primaryContainer
                              : Colors.transparent,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        alignment: Alignment.center,
                        child: Text(
                          label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.labelMedium
                              ?.copyWith(
                                color: _activeSection == label
                                    ? Theme.of(context)
                                          .colorScheme
                                          .onPrimaryContainer
                                    : Theme.of(context)
                                          .colorScheme
                                          .onSurfaceVariant,
                                fontWeight: _activeSection == label
                                    ? FontWeight.w700
                                    : FontWeight.w500,
                              ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }

  void _scrollToSection(GlobalKey key) {
    final renderObject = key.currentContext?.findRenderObject();
    if (renderObject is! RenderBox || !_detailsScrollController.hasClients) {
      return;
    }
    final pinLine = MediaQuery.paddingOf(context).top + kToolbarHeight + 8;
    final target =
        (_detailsScrollController.offset +
                renderObject.localToGlobal(Offset.zero).dy -
                pinLine)
            .clamp(0.0, _detailsScrollController.position.maxScrollExtent)
            .toDouble();
    _detailsScrollController.animateTo(
      target,
      duration: const Duration(milliseconds: 320),
      curve: Curves.easeOutCubic,
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        automaticallyImplyLeading: false,
        backgroundColor: _showSectionTitle
            ? Theme.of(context).colorScheme.surface
            : Colors.transparent,
        surfaceTintColor: _showSectionTitle
            ? Theme.of(context).colorScheme.surface
            : Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        systemOverlayStyle: _showSectionTitle
            ? SystemUiOverlayStyle.dark
            : SystemUiOverlayStyle.light,
        title: _showSectionTitle ? _sectionNavigation() : null,
        titleSpacing: 0,
        leading: Padding(
          padding: const EdgeInsets.only(left: 8),
          child: _galleryOverlayButton(
            icon: Icons.arrow_back_rounded,
            tooltip: "Back",
            onPressed: () => Navigator.of(context).maybePop(),
          ),
        ),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: _galleryOverlayButton(
              icon: _wishlisted ? Icons.favorite : Icons.favorite_border,
              tooltip: _wishlisted ? "Remove from wishlist" : "Add to wishlist",
              onPressed: _wishlistBusy ? null : _toggleWishlist,
              iconColor: _wishlisted ? Colors.red : null,
            ),
          ),
        ],
      ),
      bottomNavigationBar: _loading || _product == null
          ? null
          : SafeArea(
              child: Container(
                padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
                decoration: BoxDecoration(
                  color: Colors.white,
                  border: Border(
                    top: BorderSide(
                      color: Theme.of(context).colorScheme.outlineVariant,
                    ),
                  ),
                ),
                child: Row(
                  children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          "Total",
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                        Text(
                          _priceText(_price * _quantity),
                          style: Theme.of(context).textTheme.titleLarge
                              ?.copyWith(fontWeight: FontWeight.w800),
                        ),
                      ],
                    ),
                    const SizedBox(width: 12),
                    Expanded(child: _addButton()),
                    const SizedBox(width: 8),
                    OutlinedButton(
                      onPressed: _remainingToAdd > 0 ? _buyNow : null,
                      child: const Text("Buy now"),
                    ),
                  ],
                ),
              ),
            ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null || _product == null
          ? Center(
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 24,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(_error ?? "Product not found"),
                    const SizedBox(height: 12),
                    FilledButton(onPressed: _load, child: const Text("Retry")),
                  ],
                ),
              ),
            )
          : NotificationListener<ScrollNotification>(
              onNotification: _handleDetailsScroll,
              child: ListView(
                controller: _detailsScrollController,
                padding: EdgeInsets.zero,
                children: [
                  Stack(
                    clipBehavior: Clip.none,
                    children: [
                      Positioned(
                        top: 0,
                        left: 0,
                        right: 0,
                        child: _imageGallery(),
                      ),
                      Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          SizedBox(height: _galleryHeight - _galleryOverlap),
                          Container(
                            key: _detailsSectionKey,
                            padding: const EdgeInsets.fromLTRB(12, 32, 12, 16),
                            decoration: BoxDecoration(
                              color: Theme.of(context).colorScheme.surface,
                              borderRadius: const BorderRadius.vertical(
                                top: Radius.circular(26),
                              ),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                if (_ratingCount > 0 || _soldCount > 0)
                                  Padding(
                                    padding: const EdgeInsets.only(bottom: 8),
                                    child: Row(
                                      children: [
                                        const Icon(
                                          Icons.star,
                                          size: 16,
                                          color: Color(0xFFF4B740),
                                        ),
                                        const SizedBox(width: 4),
                                        Text(
                                          _ratingCount > 0
                                              ? "${_ratingAverage.toStringAsFixed(1)} ($_ratingCount)"
                                              : "No reviews",
                                          style: Theme.of(context)
                                              .textTheme
                                              .bodySmall,
                                        ),
                                        const SizedBox(width: 10),
                                        Text(
                                          "${_soldCount.toString()} sold",
                                          style: Theme.of(context)
                                              .textTheme
                                              .bodySmall,
                                        ),
                                      ],
                                    ),
                                  ),
                                Text(
                                  _product!["name"]?.toString() ?? "Product",
                                  style: Theme.of(context)
                                      .textTheme
                                      .headlineSmall
                                      ?.copyWith(fontWeight: FontWeight.w800),
                                ),
                                if ((_product!["brandName"]?.toString() ?? "")
                                    .isNotEmpty)
                                  Padding(
                                    padding: const EdgeInsets.only(top: 4),
                                    child: Text(
                                      _product!["brandName"].toString(),
                                      style: Theme.of(context)
                                          .textTheme
                                          .bodySmall,
                                    ),
                                  ),
                                const SizedBox(height: 8),
                                Row(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.baseline,
                                  textBaseline: TextBaseline.alphabetic,
                                  children: [
                                    Text(
                                      _priceText(_price),
                                      style: Theme.of(context)
                                          .textTheme
                                          .titleLarge
                                          ?.copyWith(
                                            fontWeight: FontWeight.w800,
                                            color: Theme.of(context)
                                                .colorScheme
                                                .primary,
                                          ),
                                    ),
                                    if (_listPrice > _price) ...[
                                      const SizedBox(width: 8),
                                      Text(
                                        _priceText(_listPrice),
                                        style: Theme.of(context)
                                            .textTheme
                                            .bodyMedium
                                            ?.copyWith(
                                              decoration:
                                                  TextDecoration.lineThrough,
                                            ),
                                      ),
                                    ],
                                  ],
                                ),
                                const SizedBox(height: 16),
                                if (_themeKeys.isNotEmpty) _variantSelector(),
                                const SizedBox(height: 16),
                                _storeOfferSelector(),
                                if (_selectedSellerOffer != null)
                                  Align(
                                    alignment: Alignment.centerLeft,
                                    child: TextButton.icon(
                                      onPressed: _openSelectedStore,
                                      icon: const Icon(
                                        Icons.storefront_outlined,
                                        size: 18,
                                      ),
                                      label: const Text("View store profile"),
                                    ),
                                  ),
                                const SizedBox(height: 12),
                                Text(
                                  _available > 0 ? "In stock" : "Out of stock",
                                  style: TextStyle(
                                    color: _available > 0
                                        ? Colors.green
                                        : Theme.of(context).colorScheme.error,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                const SizedBox(height: 12),
                                Row(
                                  children: [
                                    const Text("Quantity"),
                                    const SizedBox(width: 12),
                                    IconButton(
                                      visualDensity: VisualDensity.compact,
                                      onPressed: _quantity > 1
                                          ? () => setState(() => _quantity -= 1)
                                          : null,
                                      icon: const Icon(
                                        Icons.remove_circle_outline,
                                      ),
                                    ),
                                    Text(
                                      "$_quantity",
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                    IconButton(
                                      visualDensity: VisualDensity.compact,
                                      onPressed: _quantity < _remainingToAdd
                                          ? () => setState(() => _quantity += 1)
                                          : null,
                                      icon: const Icon(
                                        Icons.add_circle_outline,
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 8),
                                Container(
                                  width: double.infinity,
                                  padding: const EdgeInsets.all(10),
                                  decoration: BoxDecoration(
                                    color: Theme.of(context)
                                        .colorScheme
                                        .surfaceContainerHighest
                                        .withValues(alpha: 0.5),
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                  child: Row(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      const Icon(
                                        Icons.local_shipping_outlined,
                                        size: 18,
                                      ),
                                      const SizedBox(width: 8),
                                      Expanded(
                                        child: Text(
                                          _deliveryInfoText(),
                                          style: Theme.of(context)
                                              .textTheme
                                              .bodySmall,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                if ((_product!["shortDescription"]
                                            ?.toString() ??
                                        "")
                                    .isNotEmpty) ...[
                                  const SizedBox(height: 16),
                                  _descriptionContent(
                                    _product!["shortDescription"].toString(),
                                    style: Theme.of(context)
                                        .textTheme
                                        .bodyLarge,
                                    expandable: false,
                                  ),
                                ],
                                if (_keyFeatures.isNotEmpty) ...[
                                  const SizedBox(height: 16),
                                  _attributeSection(
                                    "Key features",
                                    _keyFeatures,
                                  ),
                                ],
                                _specificationsInline(),
                                if ((_product!["description"]?.toString() ?? "")
                                    .isNotEmpty) ...[
                                  const SizedBox(height: 24),
                                  Text(
                                    "Description",
                                    key: _descriptionSectionKey,
                                    style: Theme.of(context)
                                        .textTheme
                                        .titleMedium
                                        ?.copyWith(fontWeight: FontWeight.w800),
                                  ),
                                  const SizedBox(height: 8),
                                  _descriptionContent(
                                    _product!["description"].toString(),
                                    style: Theme.of(context)
                                        .textTheme
                                        .bodyMedium
                                        ?.copyWith(height: 1.5),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                  Container(
                    color: Theme.of(context).colorScheme.surface,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (_related.isNotEmpty) ...[
                          _relatedSection(),
                          const SizedBox(height: 20),
                        ],
                        _reviewsSection(),
                      ],
                    ),
                  ),
                ],
              ),
            ),
    );
  }

  Widget _specificationsInline() {
    if (_specifications.isEmpty) return const SizedBox.shrink();
    final groups = <String>[];
    for (final item in _specifications) {
      final group = item["group"] ?? "General";
      if (!groups.contains(group)) groups.add(group);
    }
    if (groups.isEmpty) groups.add("General");
    final selected = groups.contains(_selectedSpecGroup)
        ? _selectedSpecGroup!
        : groups.first;
    final items = _specifications
        .where((item) => (item["group"] ?? "General") == selected)
        .toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 20),
        Text(
          "Specifications",
          style: Theme.of(context).textTheme.titleMedium
              ?.copyWith(fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 10),
        SizedBox(
          height: 42,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: groups.length,
            separatorBuilder: (_, _) => const SizedBox(width: 8),
            itemBuilder: (context, index) {
              final group = groups[index];
              return ChoiceChip(
                label: Text(
                  group,
                  style: const TextStyle(
                    color: Color(0xFF07305E),
                    fontWeight: FontWeight.w600,
                  ),
                ),
                selected: group == selected,
                onSelected: (_) => setState(() => _selectedSpecGroup = group),
              );
            },
          ),
        ),
        const SizedBox(height: 8),
        Text(
          selected,
          style: Theme.of(context).textTheme.titleSmall?.copyWith(
            fontWeight: FontWeight.w800,
            color: const Color(0xFF07305E),
          ),
        ),
        const SizedBox(height: 6),
        _attributeSection("", items, table: true),
      ],
    );
  }

  Widget _attributeSection(
    String title,
    List<Map<String, String>> items, {
    bool table = false,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (title.isNotEmpty) ...[
          Text(
            title,
            style: Theme.of(context).textTheme.titleMedium
                ?.copyWith(fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 6),
        ],
        Container(
          decoration: table
              ? BoxDecoration(
                  border: Border.all(
                    color: Theme.of(context).colorScheme.outlineVariant,
                  ),
                  borderRadius: BorderRadius.circular(10),
                )
              : null,
          clipBehavior: table ? Clip.antiAlias : Clip.none,
          child: Column(
            children: [
              for (var i = 0; i < items.length; i++)
                Container(
                  padding: EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: table ? 10 : 6,
                  ),
                  decoration: BoxDecoration(
                    color: table && i.isOdd
                        ? Theme.of(context).colorScheme.surfaceContainerHighest
                              .withValues(alpha: 0.45)
                        : null,
                    border: table && i > 0
                        ? Border(
                            top: BorderSide(
                              color: Theme.of(context)
                                  .colorScheme
                                  .outlineVariant,
                            ),
                          )
                        : null,
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        flex: 2,
                        child: Text(
                          items[i]["label"]!,
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(flex: 3, child: Text(items[i]["value"]!)),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _reviewsSection() {
    final reviews = [..._reviews]
      ..sort((a, b) {
        DateTime date(Map<String, dynamic> review) =>
            DateTime.tryParse(
              (review["updatedAt"] ?? review["createdAt"] ?? "").toString(),
            ) ??
            DateTime(0);
        return date(b).compareTo(date(a));
      });
    final average = _ratingAverage > 0
        ? _ratingAverage
        : reviews.isEmpty
        ? 0.0
        : reviews
                  .map((r) => _num(r["rating"]).toDouble())
                  .reduce((a, b) => a + b) /
              reviews.length;
    final count = _ratingCount > 0 ? _ratingCount : reviews.length;
    final visibleReviews = reviews.take(_visibleReviews).toList();
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      "Customer reviews",
                      key: _reviewsSectionKey,
                      style: Theme.of(context).textTheme.titleMedium
                          ?.copyWith(fontWeight: FontWeight.w800),
                    ),
                    Text(
                      "$count ${count == 1 ? "review" : "reviews"}",
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              if (count > 0) ...[
                _stars(average, size: 18),
                const SizedBox(width: 6),
                Text(
                  average.toStringAsFixed(1),
                  style: Theme.of(context).textTheme.titleMedium
                      ?.copyWith(fontWeight: FontWeight.w700),
                ),
                const SizedBox(width: 8),
              ],
              FilledButton.tonal(
                onPressed: _openReviewForm,
                style: FilledButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  minimumSize: const Size(0, 40),
                ),
                child: const Text("Write a review"),
              ),
            ],
          ),
          if (reviews.isEmpty)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.surfaceContainerHighest
                    .withValues(alpha: 0.45),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                "No reviews yet. Be the first to share your thoughts.",
                style: Theme.of(context).textTheme.bodyMedium,
              ),
            )
          else
            for (final review in visibleReviews)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    CircleAvatar(
                      radius: 19,
                      backgroundColor: Theme.of(context)
                          .colorScheme
                          .surfaceContainerHighest,
                      child: Text(
                        _reviewerName(review).substring(0, 1).toUpperCase(),
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  _reviewerName(review),
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                              Text(
                                _reviewDate(review),
                                style: Theme.of(context).textTheme.bodySmall
                                    ?.copyWith(
                                      color: Theme.of(context)
                                          .colorScheme
                                          .onSurfaceVariant,
                                    ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 5),
                          _stars(_num(review["rating"]).toDouble(), size: 15),
                          if ((review["comment"]?.toString() ?? "")
                              .trim()
                              .isNotEmpty) ...[
                            const SizedBox(height: 7),
                            Text(
                              review["comment"].toString(),
                              style: Theme.of(context).textTheme.bodyMedium
                                  ?.copyWith(height: 1.4),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
              ),
          if (reviews.length > _visibleReviews)
            Center(
              child: TextButton(
                onPressed: () => setState(() => _visibleReviews += 5),
                child: Text(
                  "See more reviews (${reviews.length - _visibleReviews})",
                ),
              ),
            ),
          if (_visibleReviews > 3 && reviews.length <= _visibleReviews)
            Center(
              child: TextButton(
                onPressed: () => setState(() => _visibleReviews = 3),
                child: const Text("Show less"),
              ),
            ),
        ],
      ),
    );
  }

  Widget _stars(double rating, {double size = 16}) => Row(
    mainAxisSize: MainAxisSize.min,
    children: List.generate(
      5,
      (i) => Icon(
        i < rating.round() ? Icons.star_rounded : Icons.star_outline_rounded,
        size: size,
        color: i < rating.round()
            ? const Color(0xFFF4B740)
            : Theme.of(context).colorScheme.outlineVariant,
      ),
    ),
  );

  String _reviewDate(Map<String, dynamic> review) {
    final raw = review["updatedAt"] ?? review["createdAt"];
    final date = DateTime.tryParse(raw?.toString() ?? "")?.toLocal();
    if (date == null) return "";
    const months = [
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
    ];
    return "${months[date.month - 1]} ${date.day}, ${date.year}";
  }

  Future<void> _openReviewForm() async {
    final auth = AuthScope.of(context);
    if (auth.user == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text("Please sign in to leave a review.")),
      );
      return;
    }
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) => _ReviewFormSheet(
        onSubmit: (rating, comment) async {
          try {
            await auth.api.post(
              "/api/reviews/products/${Uri.encodeComponent(widget.productId)}",
              body: {"rating": rating, "comment": comment.trim()},
            );
            if (mounted) {
              await _load();
              if (!mounted) return null;
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text("Review submitted successfully.")),
              );
            }
            return null;
          } on ApiException catch (e) {
            return e.message;
          } catch (_) {
            return "Failed to submit your review. Please try again.";
          }
        },
      ),
    );
  }

  String _reviewerName(Map<String, dynamic> review) {
    final user = review["user"];
    if (user is Map && (user["name"]?.toString() ?? "").isNotEmpty) {
      return user["name"].toString();
    }
    return "Customer";
  }

  Widget _descriptionContent(
    String html, {
    TextStyle? style,
    bool expandable = true,
  }) {
    final imageTags = RegExp(r"<img\b[^>]*>", caseSensitive: false);
    final blocks = <Widget>[];
    var cursor = 0;

    void addText(String raw) {
      final text = _plainText(raw);
      if (text.isEmpty) return;
      blocks.add(
        Text(
          text,
          maxLines: expandable && !_descriptionExpanded ? 6 : null,
          overflow: expandable && !_descriptionExpanded
              ? TextOverflow.ellipsis
              : TextOverflow.visible,
          style: style,
        ),
      );
    }

    for (final match in imageTags.allMatches(html)) {
      addText(html.substring(cursor, match.start));
      final tag = match.group(0) ?? "";
      final sourceMatch = RegExp(
        r'''(?:src|data-src)\s*=\s*["']([^"']+)["']''',
        caseSensitive: false,
      ).firstMatch(tag);
      final source = sourceMatch?.group(1);
      if (source != null && source.trim().isNotEmpty) {
        blocks.add(_descriptionImage(source));
      }
      cursor = match.end;
    }
    addText(html.substring(cursor));

    final textLength = _plainText(html).length;
    final showMore =
        expandable &&
        !_descriptionExpanded &&
        (textLength > 260 || blocks.length > 2);
    final visibleBlocks = expandable && !_descriptionExpanded
        ? blocks.take(3).toList()
        : blocks;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var index = 0; index < visibleBlocks.length; index++) ...[
          if (index > 0) const SizedBox(height: 10),
          visibleBlocks[index],
        ],
        if (showMore)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              onPressed: () => setState(() => _descriptionExpanded = true),
              child: const Text("Read more"),
            ),
          )
        else if (expandable && _descriptionExpanded && blocks.length > 2)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              onPressed: () => setState(() => _descriptionExpanded = false),
              child: const Text("Show less"),
            ),
          )
        else if (expandable && _descriptionExpanded && textLength > 260)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              onPressed: () => setState(() => _descriptionExpanded = false),
              child: const Text("Show less"),
            ),
          ),
      ],
    );
  }

  Widget _descriptionImage(String source) {
    var url = source.trim().replaceAll("&amp;", "&");
    if (url.startsWith("//")) url = "https:$url";
    final uri = Uri.tryParse(url);
    if (uri != null && !uri.hasScheme) {
      url = Uri.parse(AppConfig.apiBaseUrl).resolveUri(uri).toString();
    }

    Widget unavailable() => Container(
      height: 140,
      color: Theme.of(context).colorScheme.surfaceContainerHighest,
      alignment: Alignment.center,
      child: const Icon(Icons.broken_image_outlined),
    );

    Widget image;
    final dataMatch = RegExp(
      r"^data:image/[^;]+;base64,(.*)$",
      caseSensitive: false,
      dotAll: true,
    ).firstMatch(url);
    if (dataMatch != null) {
      try {
        image = Image.memory(
          base64Decode(dataMatch.group(1)!),
          fit: BoxFit.contain,
          errorBuilder: (_, _, _) => unavailable(),
        );
      } catch (_) {
        image = unavailable();
      }
    } else {
      image = LayoutBuilder(
        builder: (context, constraints) => Image.network(
          url,
          width: constraints.maxWidth,
          fit: BoxFit.contain,
          errorBuilder: (_, _, _) => unavailable(),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: ClipRRect(borderRadius: BorderRadius.circular(10), child: image),
    );
  }

  Widget _relatedSection() {
    if (_related.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            "Related products",
            key: _relatedSectionKey,
            style: Theme.of(context).textTheme.titleMedium
                ?.copyWith(fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 12),
          SizedBox(
            height: 220,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              physics: const BouncingScrollPhysics(),
              padding: const EdgeInsets.only(right: 4),
              itemCount: _related.length,
              separatorBuilder: (_, _) => const SizedBox(width: 12),
              itemBuilder: (context, index) =>
                  SizedBox(width: 156, child: _relatedCard(_related[index])),
            ),
          ),
        ],
      ),
    );
  }

  Widget _relatedCard(Map<String, dynamic> item) {
    final images = item["images"];
    final image = images is List && images.isNotEmpty
        ? images.first.toString()
        : (item["image"] ?? item["imageUrl"] ?? item["mainImage"])
                  ?.toString() ??
              "";
    final id = item["_id"]?.toString() ?? "";

    return SizedBox(
      width: double.infinity,
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: id.isEmpty
            ? null
            : () => Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => ProductDetailScreen(productId: id),
                ),
              ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            AspectRatio(
              aspectRatio: 1,
              child: Container(
                width: double.infinity,
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(12),
                ),
                clipBehavior: Clip.antiAlias,
                child: image.isEmpty
                    ? const Icon(Icons.image_not_supported_outlined)
                    : Image.network(
                        image,
                        fit: BoxFit.cover,
                        errorBuilder: (_, _, _) =>
                            const Icon(Icons.image_not_supported_outlined),
                      ),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              item["name"]?.toString() ?? "Product",
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.bodySmall,
            ),
            Text(
              _priceText(_num(item["price"])),
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
          ],
        ),
      ),
    );
  }

  Widget _imageGallery() {
    final images = _images;
    if (images.isEmpty) {
      return Container(
        height: _galleryHeight,
        color: Theme.of(context).colorScheme.surfaceContainerHighest,
        child: const Center(child: Icon(Icons.image_not_supported_outlined)),
      );
    }
    return SizedBox(
      height: _galleryHeight,
      child: Stack(
        fit: StackFit.expand,
        children: [
          PageView.builder(
            controller: _pageController,
            itemCount: images.length,
            onPageChanged: (index) => setState(() => _imageIndex = index),
            itemBuilder: (context, index) => Image.network(
              images[index],
              fit: BoxFit.cover,
              errorBuilder: (_, _, _) =>
                  const Center(child: Icon(Icons.image_not_supported_outlined)),
            ),
          ),
          if (images.length > 1)
            Positioned(
              bottom: 52,
              left: 0,
              right: 0,
              child: Center(
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 7,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.38),
                    borderRadius: BorderRadius.circular(99),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: List.generate(
                      images.length,
                      (index) => Container(
                        width: index == _imageIndex ? 18 : 7,
                        height: 7,
                        margin: const EdgeInsets.symmetric(horizontal: 3),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(99),
                          color: index == _imageIndex
                              ? Colors.white
                              : Colors.white.withValues(alpha: 0.55),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _storeOfferSelector() {
    final offers = _sellerOffers;
    if (offers.isEmpty) return const SizedBox.shrink();
    final selectedId = _selectedSellerListingId;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          offers.length > 1 ? "Choose a store" : "Sold by",
          style: Theme.of(context).textTheme.titleSmall
              ?.copyWith(fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 8),
        SizedBox(
          height: 56,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: offers.length,
            separatorBuilder: (_, _) => const SizedBox(width: 8),
            itemBuilder: (context, index) {
              final offer = offers[index];
              final listingId = _listingIdForOffer(offer);
              final active = listingId != null && listingId == selectedId;
              final available = _num(offer["availableQuantity"]).toInt();
              final storeName = offer["sellerName"]?.toString().trim();
              return InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: available > 0 ? () => _selectStoreOffer(offer) : null,
                child: Container(
                  width: 190,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: active
                        ? Theme.of(context).colorScheme.primaryContainer
                              .withValues(alpha: 0.55)
                        : Theme.of(context).colorScheme.surface,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: active
                          ? Theme.of(context).colorScheme.primary
                          : Theme.of(context).colorScheme.outlineVariant,
                      width: active ? 1.7 : 1,
                    ),
                  ),
                  child: Row(
                    children: [
                      CircleAvatar(
                        radius: 17,
                        backgroundColor: Theme.of(context).colorScheme.primary
                            .withValues(alpha: 0.1),
                        child: Icon(
                          Icons.storefront_outlined,
                          size: 17,
                          color: Theme.of(context).colorScheme.primary,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          (storeName == null || storeName.isEmpty)
                              ? "Novaorizon store"
                              : storeName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                      ),
                      if (active)
                        Icon(
                          Icons.check_circle,
                          size: 18,
                          color: Theme.of(context).colorScheme.primary,
                        ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  void _openSelectedStore() {
    final offer = _selectedSellerOffer;
    if (offer == null) return;
    final storeId = offer["sellerId"]?.toString();
    final slug = offer["sellerSlug"]?.toString().trim();
    final identifier = slug != null && slug.isNotEmpty ? slug : storeId;
    if (identifier == null || identifier.isEmpty) return;
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => StoreProfileScreen(storeIdentifier: identifier),
      ),
    );
  }

  String _deliveryInfoText() {
    final offer = _selectedSellerOffer;
    if (offer == null) {
      return "Estimated delivery: ${_deliveryTime ?? "calculated at checkout"}"
          "${_shippingAddressLabel == null ? "" : " · shipping to $_shippingAddressLabel"}.\n"
          "Shipped by: ${_carrierName ?? "Store fulfillment"} · Shipping cost shown at checkout.";
    }
    final storeName = offer["sellerName"]?.toString().trim();
    final name = storeName == null || storeName.isEmpty
        ? "the selected store"
        : storeName;
    final fee = _num(offer["deliveryFee"]);
    final days = _num(offer["estimatedDeliveryDays"]).toInt();
    final threshold = offer["freeDeliveryThreshold"] == null
        ? 0
        : _num(offer["freeDeliveryThreshold"]);
    final regions = offer["deliveryRegions"] is List
        ? (offer["deliveryRegions"] as List)
              .map((value) => value.toString().trim())
              .where((value) => value.isNotEmpty)
              .toList()
        : <String>[];
    final parts = <String>[
      "Delivery coordinated by $name",
      "${fee <= 0 ? "Free delivery" : "${_priceText(fee)} delivery"}"
          "${threshold > 0 ? " · free over ${_priceText(threshold)}" : ""}",
      if (days > 0) "Estimated $days days",
      if (regions.isNotEmpty) "Regions: ${regions.join(", ")}",
      if (_shippingAddressLabel != null) "Shipping to $_shippingAddressLabel",
    ];
    return "${parts.join(" · ")}\nCash on delivery is collected by the store.";
  }

  Widget _variantSelector() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final key in _themeKeys) ...[
          Text(
            _humanize(key),
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 8),
          SizedBox(
            height: 132,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: _valuesFor(key).length,
              separatorBuilder: (_, _) => const SizedBox(width: 8),
              itemBuilder: (context, index) {
                final value = _valuesFor(key)[index];
                final variant = _variantForValue(key, value);
                final active = _selected[key] == value;
                final available =
                    variant == null ||
                    (_num(variant["quantity"]) - _num(variant["reserved"]))
                            .toInt() >
                        0;
                final images = variant?["images"];
                final image = images is List && images.isNotEmpty
                    ? images.first.toString()
                    : "";
                final price = _num(variant?["price"]);

                return Opacity(
                  opacity: available ? 1 : 0.4,
                  child: InkWell(
                    borderRadius: BorderRadius.circular(12),
                    onTap: available
                        ? () => setState(() {
                            _selected[key] = value;
                            _syncSelectedStore();
                            final availableNow = _remainingToAdd;
                            _quantity = availableNow > 0
                                ? _quantity.clamp(1, availableNow).toInt()
                                : 1;
                          })
                        : null,
                    child: Container(
                      width: 96,
                      padding: const EdgeInsets.all(4),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: active
                              ? const Color(0xFF07305E)
                              : Theme.of(context).colorScheme.outlineVariant,
                          width: active ? 2 : 1,
                        ),
                      ),
                      child: Column(
                        children: [
                          Expanded(
                            child: Container(
                              width: double.infinity,
                              decoration: BoxDecoration(
                                color: Theme.of(context)
                                    .colorScheme
                                    .surfaceContainerHighest,
                                borderRadius: BorderRadius.circular(8),
                              ),
                              clipBehavior: Clip.antiAlias,
                              child: image.isEmpty
                                  ? const Icon(
                                      Icons.image_not_supported_outlined,
                                      size: 24,
                                    )
                                  : Image.network(
                                      image,
                                      fit: BoxFit.cover,
                                      errorBuilder: (_, _, _) => const Icon(
                                        Icons.image_not_supported_outlined,
                                        size: 24,
                                      ),
                                    ),
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            value,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: active ? const Color(0xFF07305E) : null,
                            ),
                          ),
                          if (price > 0)
                            Text(
                              _priceText(price),
                              maxLines: 1,
                              style: const TextStyle(fontSize: 9),
                            ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
          const SizedBox(height: 14),
        ],
      ],
    );
  }

  Map<String, dynamic>? _variantForValue(String key, String value) {
    for (final variant in _variants) {
      if (variant[key]?.toString() != value) continue;
      var matches = true;
      for (final other in _themeKeys) {
        if (other == key) continue;
        final selected = _selected[other];
        if (selected != null && variant[other]?.toString() != selected) {
          matches = false;
          break;
        }
      }
      if (matches) return variant;
    }
    for (final variant in _variants) {
      if (variant[key]?.toString() == value) return variant;
    }
    return null;
  }

  List<String> _valuesFor(String key) {
    final values = <String>{};
    for (final variant in _variants) {
      final value = variant[key]?.toString();
      if (value != null && value.isNotEmpty) values.add(value);
    }
    return values.toList();
  }

  Widget _addButton() {
    return FilledButton.icon(
      onPressed: _remainingToAdd <= 0 ? null : _addToCart,
      icon: const Icon(Icons.shopping_bag_outlined),
      label: Text(
        _available <= 0
            ? "Out of stock"
            : _remainingToAdd <= 0
            ? "Limit reached"
            : "Add to cart",
      ),
    );
  }

  String? get _variantId {
    final variant = _matchedVariant;
    return variant?["variantId"]?.toString() ??
        variant?["_id"]?.toString() ??
        variant?["sku"]?.toString();
  }

  Future<void> _addToCart({bool openCheckout = false}) async {
    final cart = CartScope.of(context);
    final available = _available;
    final alreadyInCart = cart.items
        .where(
          (item) =>
              item.productId == widget.productId &&
              item.variant == _variantId &&
              (_selectedSellerListingId == null ||
                  item.sellerListingId == _selectedSellerListingId),
        )
        .fold(0, (total, item) => total + item.quantity);
    final remaining = (available - alreadyInCart).clamp(0, 9999).toInt();
    if (remaining <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            available <= 0
                ? "Out of stock"
                : "The available quantity is already in your cart.",
          ),
        ),
      );
      return;
    }
    final quantity = _quantity.clamp(1, remaining).toInt();
    if (quantity != _quantity) {
      setState(() => _quantity = quantity);
    }
    await cart.add(
      productId: widget.productId,
      variant: _variantId,
      sellerListingId: _selectedSellerListingId,
      quantity: quantity,
    );
    if (!mounted) return;
    if (cart.error == null) {
      final remainingAfterAdd = _remainingToAdd;
      setState(() {
        _quantity = remainingAfterAdd > 0
            ? _quantity.clamp(1, remainingAfterAdd).toInt()
            : 1;
      });
    }
    if (openCheckout && cart.error == null) {
      Navigator.of(context)
          .push(MaterialPageRoute(builder: (_) => const CheckoutScreen()));
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          cart.error ?? "Added ${_product?["name"] ?? "item"} to cart",
        ),
      ),
    );
  }

  Future<void> _buyNow() async {
    await _addToCart(openCheckout: true);
  }
}

class _ReviewFormSheet extends StatefulWidget {
  const _ReviewFormSheet({required this.onSubmit});

  final Future<String?> Function(int rating, String comment) onSubmit;

  @override
  State<_ReviewFormSheet> createState() => _ReviewFormSheetState();
}

class _ReviewFormSheetState extends State<_ReviewFormSheet> {
  final TextEditingController _commentController = TextEditingController();
  int _rating = 5;
  bool _submitting = false;
  String? _error;

  @override
  void dispose() {
    _commentController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final comment = _commentController.text.trim();
    if (comment.isEmpty) {
      setState(() => _error = "Please write a review.");
      return;
    }
    setState(() {
      _submitting = true;
      _error = null;
    });
    final error = await widget.onSubmit(_rating, comment);
    if (!mounted) return;
    if (error == null) {
      Navigator.of(context).pop();
      return;
    }
    setState(() {
      _submitting = false;
      _error = error;
    });
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 8, 20, 20 + bottomInset),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            "Write a review",
            style: Theme.of(context).textTheme.titleLarge
                ?.copyWith(fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 18),
          DropdownButtonFormField<int>(
            initialValue: _rating,
            decoration: const InputDecoration(labelText: "Rating"),
            items: const [
              DropdownMenuItem(value: 5, child: Text("5 – Excellent")),
              DropdownMenuItem(value: 4, child: Text("4 – Good")),
              DropdownMenuItem(value: 3, child: Text("3 – Fair")),
              DropdownMenuItem(value: 2, child: Text("2 – Poor")),
              DropdownMenuItem(value: 1, child: Text("1 – Terrible")),
            ],
            onChanged: _submitting
                ? null
                : (value) => setState(() => _rating = value ?? 5),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _commentController,
            enabled: !_submitting,
            minLines: 4,
            maxLines: 6,
            maxLength: 1000,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(
              labelText: "Comment",
              hintText: "Write your review",
              alignLabelWithHint: true,
            ),
          ),
          if (_error != null) ...[
            const SizedBox(height: 4),
            Text(
              _error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ],
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              onPressed: _submitting ? null : _submit,
              child: _submitting
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Text("Submit review"),
            ),
          ),
        ],
      ),
    );
  }
}

String _humanize(String value) {
  final spaced = value.replaceAllMapped(
    RegExp(r"([a-z])([A-Z])"),
    (match) => "${match[1]} ${match[2]}",
  );
  return spaced
      .replaceAll("_", " ")
      .replaceFirst(
        spaced.substring(0, 1),
        spaced.substring(0, 1).toUpperCase(),
      );
}

num _num(dynamic value) {
  if (value is num) return value;
  return num.tryParse(value?.toString() ?? "") ?? 0;
}

String _priceText(num value) {
  final rounded = value.round().toString();
  final formatted = rounded.replaceAllMapped(
    RegExp(r"\B(?=(\d{3})+(?!\d))"),
    (_) => " ",
  );
  return "$formatted F";
}

String _plainText(String input) {
  var text = input
      .replaceAll(RegExp(r"<br\s*/?>", caseSensitive: false), "\n")
      .replaceAll(RegExp(r"</p>", caseSensitive: false), "\n")
      .replaceAll(RegExp(r"<li[^>]*>", caseSensitive: false), "• ")
      .replaceAll(RegExp(r"<[^>]+>"), "")
      .replaceAll("&nbsp;", " ")
      .replaceAll("&amp;", "&")
      .replaceAll("&lt;", "<")
      .replaceAll("&gt;", ">")
      .replaceAll("&quot;", '"')
      .replaceAll("&#39;", "'")
      .replaceAll("&rsquo;", "'")
      .replaceAll("&lsquo;", "'")
      .replaceAll("&ldquo;", '"')
      .replaceAll("&rdquo;", '"');
  text = text.replaceAll(RegExp(r"[ \t]+\n"), "\n");
  text = text.replaceAll(RegExp(r"\n{3,}"), "\n\n");
  return text.trim();
}

String _displayValue(dynamic value) {
  if (value == null) return "";
  if (value is List) {
    return value.map((e) => e.toString()).where((e) => e.isNotEmpty).join(", ");
  }
  if (value is Map) {
    if (value["value"] != null && value["unit"] != null) {
      return "${value["value"]} ${value["unit"]}";
    }
    return value.values.map((e) => e.toString()).join(", ");
  }
  return value.toString();
}
