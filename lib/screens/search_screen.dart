import "dart:async";

import "package:material_ui/material_ui.dart";

import "../services/api_client.dart";
import "../widgets/card_actions.dart";
import "product_detail_screen.dart";

class SearchScreen extends StatefulWidget {
  const SearchScreen({super.key});

  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  final ApiClient _api = ApiClient();
  final TextEditingController _controller = TextEditingController();
  static const int _pageSize = 20;
  bool _loading = true;
  String? _error;
  List<Map<String, dynamic>> _products = [];
  List<Map<String, String>> _categoryOptions = [];
  List<Map<String, dynamic>> _brandOptions = [];
  List<Map<String, dynamic>> _attributeDefinitions = [];
  Map<String, String> _selectedAttributes = {};
  String? _categoryId;
  String? _brandId;
  num? _priceMin;
  num? _priceMax;
  int _page = 1;
  int _totalCount = 0;
  int _requestGeneration = 0;
  int _attributeRequestGeneration = 0;
  String? _attributeCategoryId;
  Timer? _searchTimer;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _searchTimer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final generation = ++_requestGeneration;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final responses = await Future.wait<dynamic>([
        _api.get(
          "/api/catalog/products?page=1&pageSize=$_pageSize&sort=createdAt",
        ),
        _api.get("/api/catalog/categories/tree"),
      ]);
      final rawProducts = responses.first;
      final rawCategories = responses.last;
      final products = rawProducts is Map<String, dynamic>
          ? rawProducts["products"]
          : null;
      final categories = rawCategories is List
          ? rawCategories
                .whereType<Map<String, dynamic>>()
                .map((category) {
                  final id = category["_id"]?.toString() ?? "";
                  final name = category["name"]?.toString() ?? "";
                  return {"id": id, "name": name};
                })
                .where((category) => category["id"]!.isNotEmpty)
                .toList()
          : <Map<String, String>>[];
      if (!mounted || generation != _requestGeneration) return;
      setState(() {
        _products = products is List
            ? products.whereType<Map<String, dynamic>>().toList()
            : [];
        _categoryOptions = categories;
        _totalCount = rawProducts is Map<String, dynamic>
            ? _int(rawProducts["total"])
            : _products.length;
        _loading = false;
      });
      final attributeCategoryId =
          _categoryId ?? _categoryIdFromProduct(_firstProduct(_products));
      if (attributeCategoryId != null) {
        _loadAttributeDefinitions(attributeCategoryId);
      }
    } on ApiException catch (e) {
      if (mounted && generation == _requestGeneration) {
        setState(() {
          _error = e.message;
          _loading = false;
        });
      }
    }
  }

  List<Map<String, String>> get _categories => _categoryOptions;

  String? _categoryIdFromProduct(Map<String, dynamic>? product) {
    final raw = product?["categoryId"] ?? product?["category_id"];
    final value = raw is Map ? raw["_id"] ?? raw["id"] : raw;
    final id = value?.toString();
    return id == null || id.isEmpty ? null : id;
  }

  Map<String, dynamic>? _firstProduct(List<Map<String, dynamic>> products) =>
      products.isEmpty ? null : products.first;

  Future<void> _loadAttributeDefinitions(String? categoryId) async {
    if (categoryId == null || categoryId.isEmpty) {
      _attributeRequestGeneration++;
      if (_attributeCategoryId != null && mounted) {
        setState(() {
          _attributeCategoryId = null;
          _attributeDefinitions = [];
          _selectedAttributes = {};
        });
      }
      return;
    }
    if (_attributeCategoryId == categoryId) return;
    final generation = ++_attributeRequestGeneration;
    setState(() {
      _attributeCategoryId = categoryId;
      _attributeDefinitions = [];
      _selectedAttributes = {};
    });
    try {
      final raw = await _api.get(
        "/api/catalog/categories/${Uri.encodeComponent(categoryId)}/attribute-sets",
      );
      if (!mounted || generation != _attributeRequestGeneration) return;
      final definitions = <Map<String, dynamic>>[];
      final seen = <String>{};
      void walk(List<dynamic> groups) {
        for (final group in groups.whereType<Map<String, dynamic>>()) {
          for (final attribute
              in (group["attributes"] is List
                      ? group["attributes"] as List
                      : const <dynamic>[])
                  .whereType<Map<String, dynamic>>()) {
            final code = attribute["code"]?.toString() ?? "";
            final type = attribute["type"]?.toString().toLowerCase() ?? "";
            if (code.isEmpty || type == "file" || !seen.add(code)) continue;
            final options = attribute["options"] is List
                ? (attribute["options"] as List)
                      .map((option) => option.toString().trim())
                      .where(_isFilterableAttributeValue)
                      .toSet()
                      .toList()
                : <String>[];
            definitions.add({
              "code": code,
              "name": attribute["name"]?.toString() ?? code,
              "options": options,
            });
          }
          if (group["children"] is List) {
            walk(group["children"] as List);
          }
        }
      }

      if (raw is List) {
        for (final set in raw.whereType<Map<String, dynamic>>()) {
          final code = set["code"]?.toString().toLowerCase() ?? "";
          if (code != "keyfeatures" && code != "specifications") continue;
          final groups = set["groups"];
          if (groups is List) walk(groups);
        }
      }
      setState(() => _attributeDefinitions = definitions);
    } catch (_) {
      if (!mounted || generation != _attributeRequestGeneration) return;
      setState(() => _attributeDefinitions = []);
    }
  }

  List<String> _attributeValues(Map<String, dynamic> definition) {
    final code = definition["code"]?.toString() ?? "";
    final values = <String>{
      if (definition["options"] is List)
        ...(definition["options"] as List).map((value) => value.toString()),
    };
    for (final product in _products) {
      final value = _formatAttributeValue(product[code]);
      if (_isFilterableAttributeValue(value)) values.add(value);
    }
    return values.where(_isFilterableAttributeValue).toList()..sort();
  }

  Future<void> _editAttributeFilters() async {
    final selected = Map<String, String>.from(_selectedAttributes);
    final result = await showModalBottomSheet<Map<String, String>>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheetContext) => StatefulBuilder(
        builder: (context, setSheetState) => SafeArea(
          child: SizedBox(
            height: MediaQuery.sizeOf(context).height * 0.72,
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          "Product filters",
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                      ),
                      TextButton(
                        onPressed: () => setSheetState(selected.clear),
                        child: const Text("Clear"),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    children: [
                      for (final definition in _attributeDefinitions)
                        if (_attributeValues(definition).isNotEmpty) ...[
                          Padding(
                            padding: const EdgeInsets.only(top: 12, bottom: 8),
                            child: Text(
                              definition["name"]?.toString() ?? "Attribute",
                              style: Theme.of(context).textTheme.titleSmall,
                            ),
                          ),
                          Wrap(
                            spacing: 8,
                            runSpacing: 4,
                            children: [
                              for (final value in _attributeValues(definition))
                                FilterChip(
                                  label: Text(value),
                                  selected:
                                      selected[definition["code"]] == value,
                                  onSelected: (checked) => setSheetState(() {
                                    final code = definition["code"].toString();
                                    if (checked) {
                                      selected[code] = value;
                                    } else {
                                      selected.remove(code);
                                    }
                                  }),
                                ),
                            ],
                          ),
                        ],
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 10, 20, 16),
                  child: SizedBox(
                    width: double.infinity,
                    child: FilledButton(
                      onPressed: () => Navigator.pop(sheetContext, selected),
                      child: const Text("Apply filters"),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    if (!mounted || result == null) return;
    setState(() => _selectedAttributes = result);
    _scheduleSearch();
  }

  void _scheduleSearch({bool resetPage = true}) {
    if (resetPage) _page = 1;
    final generation = ++_requestGeneration;
    _searchTimer?.cancel();
    setState(() {
      _loading = true;
      _error = null;
    });
    _searchTimer = Timer(
      const Duration(milliseconds: 300),
      () => _runSearch(generation),
    );
  }

  Future<void> _runSearch(int generation) async {
    final query = _controller.text.trim();
    final categoryId = _categoryId;
    final brandId = _brandId;
    try {
      if (query.isEmpty &&
          categoryId == null &&
          brandId == null &&
          _priceMin == null &&
          _priceMax == null &&
          _selectedAttributes.isEmpty) {
        final raw = await _api.get(
          "/api/catalog/products?page=$_page&pageSize=$_pageSize&sort=createdAt",
        );
        if (!mounted || generation != _requestGeneration) return;
        final products = raw is Map<String, dynamic> ? raw["products"] : null;
        setState(() {
          _products = products is List
              ? products.whereType<Map<String, dynamic>>().toList()
              : [];
          _totalCount = raw is Map<String, dynamic>
              ? _int(raw["total"])
              : _products.length;
          _brandOptions = [];
          _loading = false;
        });
        final attributeCategoryId =
            _categoryId ?? _categoryIdFromProduct(_firstProduct(_products));
        if (attributeCategoryId != null) {
          _loadAttributeDefinitions(attributeCategoryId);
        }
        return;
      }

      final filters = <Map<String, dynamic>>[];
      if (categoryId != null) {
        filters.add({
          "term": {"categoryId": categoryId},
        });
      }
      if (brandId != null) {
        filters.add({
          "term": {"brand": brandId},
        });
      }
      if (_priceMin != null || _priceMax != null) {
        filters.add({
          "range": {
            "price": {
              if (_priceMin != null) "gte": _priceMin,
              if (_priceMax != null) "lte": _priceMax,
            },
          },
        });
      }
      for (final entry in _selectedAttributes.entries) {
        filters.add({
          "attribute": {"key": entry.key, "value": entry.value},
        });
      }
      final keywordFuture = _api.post(
        "/api/search/products",
        body: {
          "query": query,
          "filters": filters,
          "page": _page,
          "size": _pageSize,
          "locale": ApiClient.defaultLocale,
        },
      );
      final semanticFilters = <String, dynamic>{};
      if (categoryId != null) semanticFilters["categoryId"] = categoryId;
      if (brandId != null) semanticFilters["brand"] = brandId;
      if (_priceMin != null) semanticFilters["priceMin"] = _priceMin;
      if (_priceMax != null) semanticFilters["priceMax"] = _priceMax;
      final semanticFuture =
          query.length >= 3 && _page == 1 && _selectedAttributes.isEmpty
          ? _api
                .post(
                  "/api/search/semantic",
                  body: {
                    "query": query,
                    "filters": semanticFilters,
                    "limit": _pageSize,
                    "locale": ApiClient.defaultLocale,
                  },
                )
                .catchError((_) => null)
          : Future<dynamic>.value(null);
      final keywordResult = await keywordFuture;
      if (!mounted || generation != _requestGeneration) return;

      final keywordHits = keywordResult is Map && keywordResult["hits"] is List
          ? keywordResult["hits"] as List
          : const <dynamic>[];
      final keywordRows = <Map<String, dynamic>>[];
      final seenIds = <String>{};
      for (final hit in keywordHits.whereType<Map>()) {
        final id = hit["_id"]?.toString() ?? "";
        final source = hit["_source"];
        if (source is! Map || id.isEmpty || !seenIds.add(id)) continue;
        keywordRows.add({"_id": id, ...Map<String, dynamic>.from(source)});
      }
      final aggregations = keywordResult is Map
          ? keywordResult["aggregations"]
          : null;
      final brands = aggregations is Map && aggregations["brands"] is List
          ? (aggregations["brands"] as List)
                .whereType<Map>()
                .map((brand) => Map<String, dynamic>.from(brand))
                .where((brand) => brand["_id"] != null)
                .toList()
          : <Map<String, dynamic>>[];
      final total = keywordResult is Map && keywordResult["total"] is Map
          ? _int((keywordResult["total"] as Map)["value"])
          : keywordRows.length;
      setState(() {
        _products = keywordRows;
        _brandOptions = brands;
        _totalCount = total;
        _loading = false;
      });
      final attributeCategoryId =
          categoryId ?? _categoryIdFromProduct(_firstProduct(keywordRows));
      if (attributeCategoryId != null) {
        _loadAttributeDefinitions(attributeCategoryId);
      }

      final semanticResult = await semanticFuture;
      if (!mounted ||
          generation != _requestGeneration ||
          semanticResult is! Map ||
          semanticResult["hits"] is! List) {
        return;
      }
      final mergedRows = [...keywordRows];
      for (final hit in (semanticResult["hits"] as List).whereType<Map>()) {
        if (mergedRows.length >= _pageSize) break;
        final id = hit["_id"]?.toString() ?? "";
        final source = hit["_source"];
        if (source is! Map || id.isEmpty || !seenIds.add(id)) continue;
        mergedRows.add({"_id": id, ...Map<String, dynamic>.from(source)});
      }
      if (mergedRows.length != keywordRows.length) {
        setState(() => _products = mergedRows);
      }
    } on ApiException catch (error) {
      if (!mounted || generation != _requestGeneration) return;
      setState(() {
        _error = error.message;
        _products = [];
        _totalCount = 0;
        _loading = false;
      });
    } catch (_) {
      if (!mounted || generation != _requestGeneration) return;
      setState(() {
        _error = "Could not search products. Try again.";
        _products = [];
        _totalCount = 0;
        _loading = false;
      });
    }
  }

  Future<void> _editPriceFilter() async {
    final minController = TextEditingController(
      text: _priceMin?.toString() ?? "",
    );
    final maxController = TextEditingController(
      text: _priceMax?.toString() ?? "",
    );
    final values = await showDialog<Map<String, num?>>(
      context: context,
      builder: (dialogContext) {
        String? validationError;
        return StatefulBuilder(
          builder: (context, setDialogState) => AlertDialog(
            title: const Text("Price range"),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: minController,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(labelText: "Minimum"),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: TextField(
                        controller: maxController,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(labelText: "Maximum"),
                      ),
                    ),
                  ],
                ),
                if (validationError != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(
                      validationError!,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: const Text("Cancel"),
              ),
              TextButton(
                onPressed: () => Navigator.pop(dialogContext, <String, num?>{
                  "min": null,
                  "max": null,
                }),
                child: const Text("Clear"),
              ),
              FilledButton(
                onPressed: () {
                  final min = num.tryParse(minController.text.trim());
                  final max = num.tryParse(maxController.text.trim());
                  if (min != null && max != null && min > max) {
                    setDialogState(
                      () => validationError =
                          "Minimum price must be below the maximum.",
                    );
                    return;
                  }
                  Navigator.pop(dialogContext, {"min": min, "max": max});
                },
                child: const Text("Apply"),
              ),
            ],
          ),
        );
      },
    );
    minController.dispose();
    maxController.dispose();
    if (!mounted || values == null) return;
    setState(() {
      _priceMin = values["min"];
      _priceMax = values["max"];
    });
    _scheduleSearch();
  }

  void _clearFilters() {
    _categoryId = null;
    _brandId = null;
    _priceMin = null;
    _priceMax = null;
    _selectedAttributes = {};
    _loadAttributeDefinitions(null);
    _scheduleSearch();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text("Search"),
        leading: IconButton(
          tooltip: "Close search",
          onPressed: () => Navigator.of(context).maybePop(),
          icon: const Icon(Icons.close_rounded),
        ),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
            child: TextField(
              controller: _controller,
              autofocus: true,
              textInputAction: TextInputAction.search,
              onChanged: (_) => _scheduleSearch(),
              decoration: InputDecoration(
                hintText: "Search products",
                prefixIcon: const Icon(Icons.search),
                suffixIcon: _controller.text.isEmpty
                    ? null
                    : IconButton(
                        onPressed: () {
                          _controller.clear();
                          _scheduleSearch();
                        },
                        icon: const Icon(Icons.close),
                      ),
              ),
            ),
          ),
          SizedBox(
            height: 42,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              children: [
                ChoiceChip(
                  label: const Text("All"),
                  selected: _categoryId == null,
                  onSelected: (_) {
                    _categoryId = null;
                    _selectedAttributes = {};
                    _loadAttributeDefinitions(null);
                    _scheduleSearch();
                  },
                ),
                for (final category in _categories) ...[
                  const SizedBox(width: 8),
                  ChoiceChip(
                    label: Text(category["name"]!),
                    selected: _categoryId == category["id"],
                    onSelected: (_) {
                      _categoryId = category["id"];
                      _selectedAttributes = {};
                      _loadAttributeDefinitions(category["id"]);
                      _scheduleSearch();
                    },
                  ),
                ],
              ],
            ),
          ),
          if (_brandOptions.isNotEmpty)
            SizedBox(
              height: 42,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                children: [
                  ChoiceChip(
                    label: const Text("All brands"),
                    selected: _brandId == null,
                    onSelected: (_) {
                      _brandId = null;
                      _scheduleSearch();
                    },
                  ),
                  for (final brand in _brandOptions) ...[
                    const SizedBox(width: 8),
                    ChoiceChip(
                      label: Text(brand["name"]?.toString() ?? "Brand"),
                      selected: _brandId == brand["_id"]?.toString(),
                      onSelected: (_) {
                        _brandId = brand["_id"]?.toString();
                        _scheduleSearch();
                      },
                    ),
                  ],
                ],
              ),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
            child: Row(
              children: [
                Text(
                  "$_totalCount products",
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                if (_categoryId != null ||
                    _brandId != null ||
                    _priceMin != null ||
                    _priceMax != null ||
                    _selectedAttributes.isNotEmpty)
                  TextButton(
                    onPressed: _clearFilters,
                    child: const Text("Clear filters"),
                  ),
                IconButton(
                  tooltip: "Filter by price",
                  onPressed: _editPriceFilter,
                  icon: Icon(
                    Icons.price_change_outlined,
                    color: _priceMin != null || _priceMax != null
                        ? Theme.of(context).colorScheme.primary
                        : null,
                  ),
                ),
                if (_attributeDefinitions.isNotEmpty)
                  IconButton(
                    tooltip: "Filter by product attributes",
                    onPressed: _editAttributeFilters,
                    icon: Badge(
                      isLabelVisible: _selectedAttributes.isNotEmpty,
                      label: Text(_selectedAttributes.length.toString()),
                      child: const Icon(Icons.tune_rounded),
                    ),
                  ),
                const Spacer(),
              ],
            ),
          ),
          if (_error != null)
            Padding(padding: const EdgeInsets.all(16), child: Text(_error!)),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _products.isEmpty
                ? const Center(child: Text("No products found."))
                : GridView.builder(
                    padding: const EdgeInsets.fromLTRB(12, 8, 12, 24),
                    itemCount: _products.length,
                    gridDelegate:
                        const SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: 2,
                          mainAxisSpacing: 16,
                          crossAxisSpacing: 12,
                          childAspectRatio: 0.62,
                        ),
                    itemBuilder: (context, index) =>
                        _ProductGridCard(product: _products[index]),
                  ),
          ),
          if (!_loading && _totalCount > _pageSize)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
              child: Row(
                children: [
                  OutlinedButton.icon(
                    onPressed: _page <= 1
                        ? null
                        : () {
                            _page--;
                            _scheduleSearch(resetPage: false);
                          },
                    icon: const Icon(Icons.chevron_left_rounded),
                    label: const Text("Previous"),
                  ),
                  const Spacer(),
                  Text(
                    "Page $_page of ${(_totalCount / _pageSize).ceil()}",
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  const Spacer(),
                  OutlinedButton(
                    onPressed: _page * _pageSize >= _totalCount
                        ? null
                        : () {
                            _page++;
                            _scheduleSearch(resetPage: false);
                          },
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text("Next"),
                        Icon(Icons.chevron_right_rounded),
                      ],
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _ProductGridCard extends StatelessWidget {
  const _ProductGridCard({required this.product});
  final Map<String, dynamic> product;

  @override
  Widget build(BuildContext context) {
    final images = product["images"];
    final image = images is List && images.isNotEmpty
        ? images.first.toString()
        : (product["image"]?.toString() ?? "");
    final name = product["name"]?.toString() ?? "Product";
    final price = _num(product["price"]);
    final id = product["_id"]?.toString() ?? "";

    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: () {
        final id = product["_id"]?.toString();
        if (id != null && id.isNotEmpty) {
          Navigator.of(context).push(
            MaterialPageRoute(
              builder: (_) => ProductDetailScreen(productId: id),
            ),
          );
        }
      },
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Container(
              width: double.infinity,
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(14),
              ),
              clipBehavior: Clip.antiAlias,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (image.isEmpty)
                    const Icon(Icons.image_not_supported_outlined)
                  else
                    Image.network(
                      image,
                      fit: BoxFit.cover,
                      errorBuilder: (_, _, _) =>
                          const Icon(Icons.image_not_supported_outlined),
                    ),
                  Positioned(
                    right: 6,
                    top: 6,
                    child: CardLikeButton(productId: id),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            name,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.bodyMedium
                ?.copyWith(fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 4),
          Row(
            children: [
              Text(
                _price(price),
                style: Theme.of(context).textTheme.titleSmall
                    ?.copyWith(fontWeight: FontWeight.w800),
              ),
              const Spacer(),
              QuickAddButton(productId: id),
            ],
          ),
        ],
      ),
    );
  }
}

num _num(dynamic value) =>
    value is num ? value : num.tryParse(value?.toString() ?? "") ?? 0;

int _int(dynamic value) => _num(value).toInt();

String _formatAttributeValue(dynamic value) {
  if (value == null) return "";
  if (value is List) {
    return value
        .map(_formatAttributeValue)
        .where((v) => v.isNotEmpty)
        .join(", ");
  }
  if (value is Map && value.containsKey("value")) {
    final raw = value["value"]?.toString() ?? "";
    final unit = value["unit"]?.toString().trim() ?? "";
    return unit.isEmpty ? raw : "$raw $unit";
  }
  return value.toString();
}

bool _isFilterableAttributeValue(String value) {
  final normalized = value.trim();
  return normalized.isNotEmpty &&
      normalized.length <= 200 &&
      !RegExp(r"^https?://", caseSensitive: false).hasMatch(normalized);
}

String _price(num value) {
  final rounded = value.round().toString();
  return "${rounded.replaceAllMapped(RegExp(r"\B(?=(\d{3})+(?!\d))"), (_) => " ")} F";
}
