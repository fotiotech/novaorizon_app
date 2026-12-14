import "package:material_ui/material_ui.dart";

import "../services/api_client.dart";
import "../widgets/card_actions.dart";
import "product_detail_screen.dart";

class CategoryScreen extends StatefulWidget {
  const CategoryScreen({super.key, this.initialCategoryId, this.storeId});

  final String? initialCategoryId;
  final String? storeId;

  @override
  State<CategoryScreen> createState() => _CategoryScreenState();
}

class _CategoryScreenState extends State<CategoryScreen> {
  final ApiClient _api = ApiClient();
  List<Map<String, dynamic>> _categories = [];
  List<Map<String, dynamic>> _products = [];
  String? _selectedId;
  String? _error;
  bool _loading = true;
  bool _loadingProducts = false;
  String _productSort = "featured";
  bool _inStockOnly = false;

  Map<String, Map<String, dynamic>> get _byId => {
    for (final category in _categories) category["_id"].toString(): category,
  };

  Map<String, List<Map<String, dynamic>>> get _childrenByParent {
    final result = <String, List<Map<String, dynamic>>>{};
    for (final category in _categories) {
      final parentId = category["parentId"]?.toString();
      if (parentId == null || parentId.isEmpty) continue;
      result.putIfAbsent(parentId, () => []).add(category);
    }
    for (final children in result.values) {
      children.sort((a, b) {
        final byOrder = _order(a).compareTo(_order(b));
        return byOrder != 0
            ? byOrder
            : (a["name"]?.toString() ?? "").compareTo(
                b["name"]?.toString() ?? "",
              );
      });
    }
    return result;
  }

  List<Map<String, dynamic>> get _topLevel =>
      _categories.where((category) {
        final parentId = category["parentId"]?.toString();
        return parentId == null ||
            parentId.isEmpty ||
            !_byId.containsKey(parentId);
      }).toList()..sort((a, b) {
        final byOrder = _order(a).compareTo(_order(b));
        return byOrder != 0
            ? byOrder
            : (a["name"]?.toString() ?? "").compareTo(
                b["name"]?.toString() ?? "",
              );
      });

  List<Map<String, dynamic>> get _visibleCategories {
    if (_selectedId == null) return _topLevel;
    return _childrenByParent[_selectedId] ?? [];
  }

  List<Map<String, dynamic>> get _breadcrumb {
    if (_selectedId == null) return [];
    final chain = <Map<String, dynamic>>[];
    final byId = _byId;
    var current = byId[_selectedId];
    final visited = <String>{};
    while (current != null) {
      final id = current["_id"].toString();
      if (!visited.add(id)) break;
      chain.insert(0, current);
      final parentId = current["parentId"]?.toString();
      current = parentId == null ? null : byId[parentId];
    }
    return chain;
  }

  @override
  void initState() {
    super.initState();
    _loadCategories();
  }

  Future<void> _loadCategories() async {
    try {
      final raw = await _api.get("/api/catalog/categories/tree");
      if (!mounted) return;
      final categories = raw is List
          ? raw.whereType<Map<String, dynamic>>().toList()
          : <Map<String, dynamic>>[];
      setState(() {
        _categories = categories;
        _loading = false;
      });
      final initialId = widget.initialCategoryId;
      if (initialId != null) {
        final initial = _byId[initialId];
        if (initial != null) await _selectCategory(initial);
      }
    } on ApiException catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error.message;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _error = "Could not load categories.";
        _loading = false;
      });
    }
  }

  Future<void> _selectCategory(Map<String, dynamic> category) async {
    final id = category["_id"]?.toString() ?? "";
    if (id.isEmpty) return;
    final children = _childrenByParent[id] ?? [];
    setState(() {
      _selectedId = id;
      _products = [];
      _loadingProducts = children.isEmpty;
    });
    if (children.isNotEmpty) return;

    try {
      final query = <String, String>{
        "categoryId": id,
        "page": "1",
        "pageSize": "60",
        if (widget.storeId?.isNotEmpty == true) "storeId": widget.storeId!,
      };
      final raw = await _api.get(
        "/api/catalog/products?${Uri(queryParameters: query).query}",
      );
      if (!mounted || _selectedId != id) return;
      final products = raw is Map ? raw["products"] : null;
      setState(() {
        _products = products is List
            ? products.whereType<Map<String, dynamic>>().toList()
            : [];
        _loadingProducts = false;
      });
    } catch (_) {
      if (!mounted || _selectedId != id) return;
      setState(() => _loadingProducts = false);
    }
  }

  void _showCategoryLevel(String? id) {
    setState(() {
      _selectedId = id;
      _products = [];
      _loadingProducts = false;
    });
  }

  List<Map<String, dynamic>> get _visibleProducts {
    final rows = _products.where((product) {
      if (!_inStockOnly) return true;
      return _stockOf(product) > 0;
    }).toList();
    switch (_productSort) {
      case "price_asc":
        rows.sort((a, b) => _priceOf(a).compareTo(_priceOf(b)));
      case "price_desc":
        rows.sort((a, b) => _priceOf(b).compareTo(_priceOf(a)));
      case "name":
        rows.sort(
          (a, b) => (a["name"]?.toString() ?? "").toLowerCase().compareTo(
            (b["name"]?.toString() ?? "").toLowerCase(),
          ),
        );
    }
    return rows;
  }

  num _priceOf(Map<String, dynamic> product) {
    final value = product["price"];
    if (value is num) return value;
    return num.tryParse(value?.toString() ?? "") ?? 0;
  }

  int _stockOf(Map<String, dynamic> product) {
    for (final key in const ["quantity", "stock", "availableQuantity"]) {
      final value = product[key];
      if (value is num) return value.toInt();
      final parsed = int.tryParse(value?.toString() ?? "");
      if (parsed != null) return parsed;
    }
    final offers = product["offers"];
    if (offers is List) {
      var total = 0;
      for (final offer in offers) {
        if (offer is Map && offer["quantity"] is num) {
          total += (offer["quantity"] as num).toInt();
        }
      }
      return total;
    }
    return 0;
  }

  Widget _productControls(BuildContext context) {
    return Row(
      children: [
        DropdownButton<String>(
          value: _productSort,
          underline: const SizedBox.shrink(),
          items: const [
            DropdownMenuItem(value: "featured", child: Text("Featured")),
            DropdownMenuItem(
              value: "price_asc",
              child: Text("Price: low to high"),
            ),
            DropdownMenuItem(
              value: "price_desc",
              child: Text("Price: high to low"),
            ),
            DropdownMenuItem(value: "name", child: Text("Name A-Z")),
          ],
          onChanged: (value) {
            if (value != null) setState(() => _productSort = value);
          },
        ),
        const Spacer(),
        FilterChip(
          label: const Text("In stock"),
          selected: _inStockOnly,
          onSelected: (value) => setState(() => _inStockOnly = value),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text("Categories")),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(_error!, textAlign: TextAlign.center),
                    const SizedBox(height: 12),
                    FilledButton(
                      onPressed: () {
                        setState(() {
                          _loading = true;
                          _error = null;
                        });
                        _loadCategories();
                      },
                      child: const Text("Try again"),
                    ),
                  ],
                ),
              ),
            )
          : _categories.isEmpty
          ? const Center(child: Text("No categories yet."))
          : _content(),
    );
  }

  Widget _content() {
    final breadcrumb = _breadcrumb;
    final isProductLevel =
        _selectedId != null &&
        (_childrenByParent[_selectedId]?.isEmpty ?? true);
    return CustomScrollView(
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
          sliver: SliverToBoxAdapter(
            child: Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              children: [
                TextButton(
                  onPressed: () => _showCategoryLevel(null),
                  child: const Text("Categories"),
                ),
                for (var index = 0; index < breadcrumb.length; index++) ...[
                  const Icon(Icons.chevron_right, size: 18),
                  TextButton(
                    onPressed: () =>
                        _showCategoryLevel(breadcrumb[index]["_id"].toString()),
                    child: Text(
                      breadcrumb[index]["name"]?.toString() ?? "Category",
                      style: TextStyle(
                        fontWeight: index == breadcrumb.length - 1
                            ? FontWeight.w700
                            : FontWeight.w400,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
          sliver: SliverToBoxAdapter(
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    breadcrumb.isEmpty
                        ? "Browse Categories"
                        : breadcrumb.last["name"]?.toString() ?? "Category",
                    style: Theme.of(context).textTheme.headlineSmall
                        ?.copyWith(fontWeight: FontWeight.w800),
                  ),
                ),
                if (_selectedId != null)
                  TextButton(
                    onPressed: () => _showCategoryLevel(
                      breadcrumb.length > 1
                          ? breadcrumb[breadcrumb.length - 2]["_id"].toString()
                          : null,
                    ),
                    child: const Text("Back"),
                  ),
              ],
            ),
          ),
        ),
        if (isProductLevel && _products.isNotEmpty)
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
            sliver: SliverToBoxAdapter(child: _productControls(context)),
          ),
        if (!isProductLevel && _visibleCategories.isEmpty)
          const SliverPadding(
            padding: EdgeInsets.all(24),
            sliver: SliverToBoxAdapter(
              child: Center(
                child: Text("This category has no sub-categories."),
              ),
            ),
          )
        else if (!isProductLevel)
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 24),
            sliver: SliverGrid.builder(
              itemCount: _visibleCategories.length,
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 2,
                mainAxisSpacing: 12,
                crossAxisSpacing: 12,
                childAspectRatio: 0.76,
              ),
              itemBuilder: (context, index) => _CategoryCard(
                category: _visibleCategories[index],
                children:
                    _childrenByParent[_visibleCategories[index]["_id"]
                        .toString()] ??
                    const [],
                onOpen: _selectCategory,
              ),
            ),
          )
        else if (_loadingProducts)
          const SliverFillRemaining(
            hasScrollBody: false,
            child: Center(child: CircularProgressIndicator()),
          )
        else if (_visibleProducts.isEmpty)
          const SliverFillRemaining(
            hasScrollBody: false,
            child: Center(child: Text("No products match these filters.")),
          )
        else
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 24),
            sliver: SliverGrid.builder(
              itemCount: _visibleProducts.length,
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 2,
                mainAxisSpacing: 16,
                crossAxisSpacing: 12,
                childAspectRatio: 0.62,
              ),
              itemBuilder: (context, index) => _CategoryProductCard(
                product: _visibleProducts[index],
                storeId: widget.storeId,
              ),
            ),
          ),
      ],
    );
  }
}

class _CategoryCard extends StatelessWidget {
  const _CategoryCard({
    required this.category,
    required this.children,
    required this.onOpen,
  });

  final Map<String, dynamic> category;
  final List<Map<String, dynamic>> children;
  final ValueChanged<Map<String, dynamic>> onOpen;

  @override
  Widget build(BuildContext context) {
    final name = category["name"]?.toString() ?? "Category";
    final images = category["imageUrl"];
    final image = images is List && images.isNotEmpty
        ? images.first.toString()
        : "";
    final description = category["description"]?.toString() ?? "";
    return Material(
      color: Theme.of(context).colorScheme.surface,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        onTap: () => onOpen(category),
        borderRadius: BorderRadius.circular(16),
        child: Ink(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: Theme.of(context).colorScheme.outlineVariant,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                flex: 5,
                child: ClipRRect(
                  borderRadius: const BorderRadius.vertical(
                    top: Radius.circular(16),
                  ),
                  child: SizedBox.expand(
                    child: image.isEmpty
                        ? ColoredBox(
                            color: Theme.of(context)
                                .colorScheme
                                .surfaceContainerHighest,
                            child: const Icon(
                              Icons.category_outlined,
                              size: 36,
                            ),
                          )
                        : Image.network(
                            image,
                            fit: BoxFit.cover,
                            errorBuilder: (_, _, _) => ColoredBox(
                              color: Theme.of(context)
                                  .colorScheme
                                  .surfaceContainerHighest,
                              child: const Icon(
                                Icons.category_outlined,
                                size: 36,
                              ),
                            ),
                          ),
                  ),
                ),
              ),
              Expanded(
                flex: 6,
                child: Padding(
                  padding: const EdgeInsets.all(10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.titleSmall
                            ?.copyWith(fontWeight: FontWeight.w700),
                      ),
                      if (description.isNotEmpty) ...[
                        const SizedBox(height: 4),
                        Text(
                          description,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ],
                      const Spacer(),
                      if (children.isEmpty)
                        Text(
                          "Browse products",
                          style: Theme.of(context).textTheme.labelSmall
                              ?.copyWith(
                                color: Theme.of(context).colorScheme.primary,
                                fontWeight: FontWeight.w600,
                              ),
                        )
                      else
                        Text(
                          "${children.length} sub-categories",
                          maxLines: 1,
                          style: Theme.of(context).textTheme.labelSmall
                              ?.copyWith(
                                color: Theme.of(context)
                                    .colorScheme
                                    .onSurfaceVariant,
                              ),
                        ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CategoryProductCard extends StatelessWidget {
  const _CategoryProductCard({required this.product, this.storeId});

  final Map<String, dynamic> product;
  final String? storeId;

  @override
  Widget build(BuildContext context) {
    final id = product["_id"]?.toString() ?? "";
    final images = product["images"];
    final image = images is List && images.isNotEmpty
        ? images.first.toString()
        : product["image"]?.toString() ?? "";
    final name = product["name"]?.toString() ?? "Product";
    final price = _number(product["price"]);
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: id.isEmpty
          ? null
          : () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) =>
                    ProductDetailScreen(productId: id, storeId: storeId),
              ),
            ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(14),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  image.isEmpty
                      ? ColoredBox(
                          color: Theme.of(context)
                              .colorScheme
                              .surfaceContainerHighest,
                          child: const Icon(Icons.image_not_supported_outlined),
                        )
                      : Image.network(
                          image,
                          fit: BoxFit.cover,
                          errorBuilder: (_, _, _) =>
                              const Icon(Icons.image_not_supported_outlined),
                        ),
                  if (id.isNotEmpty)
                    Positioned(
                      top: 6,
                      right: 6,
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
              Expanded(
                child: Text(
                  _formatPrice(price),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.titleSmall
                      ?.copyWith(fontWeight: FontWeight.w800),
                ),
              ),
              if (id.isNotEmpty) QuickAddButton(productId: id),
            ],
          ),
        ],
      ),
    );
  }
}

double _order(Map<String, dynamic> category) =>
    (category["sortOrder"] as num?)?.toDouble() ?? double.infinity;

num _number(dynamic value) =>
    value is num ? value : num.tryParse(value?.toString() ?? "") ?? 0;

String _formatPrice(num value) {
  final formatted = value.round().toString().replaceAllMapped(
    RegExp(r"\B(?=(\d{3})+(?!\d))"),
    (_) => " ",
  );
  return "$formatted F";
}
