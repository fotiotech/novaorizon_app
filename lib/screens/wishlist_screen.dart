import "package:material_ui/material_ui.dart";

import "../services/api_client.dart";
import "product_detail_screen.dart";

class WishlistScreen extends StatefulWidget {
  const WishlistScreen({super.key, required this.api});

  final ApiClient api;

  @override
  State<WishlistScreen> createState() => _WishlistScreenState();
}

class _WishlistScreenState extends State<WishlistScreen> {
  bool _loading = true;
  String? _error;
  List<Map<String, dynamic>> _items = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final raw = await widget.api.get("/api/wishlist");
      if (!mounted) return;
      setState(() {
        _items = raw is List
            ? raw.whereType<Map<String, dynamic>>().toList()
            : [];
        _loading = false;
      });
    } on ApiException catch (e) {
      if (mounted) {
        setState(() {
          _error = e.message;
          _loading = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text("Wishlist")),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
          ? Center(child: Text(_error!))
          : _items.isEmpty
          ? const Center(child: Text("Your wishlist is empty."))
          : RefreshIndicator(
              onRefresh: _load,
              child: GridView.builder(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 16,
                ),
                itemCount: _items.length,
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 2,
                  mainAxisSpacing: 16,
                  crossAxisSpacing: 12,
                  childAspectRatio: 0.62,
                ),
                itemBuilder: (context, index) {
                  final product = _items[index]["product"];
                  if (product is! Map<String, dynamic>) {
                    return const SizedBox.shrink();
                  }
                  return _WishlistCard(product: product);
                },
              ),
            ),
    );
  }
}

class _WishlistCard extends StatelessWidget {
  const _WishlistCard({required this.product});
  final Map<String, dynamic> product;

  @override
  Widget build(BuildContext context) {
    final images = product["images"];
    final image = images is List && images.isNotEmpty
        ? images.first.toString()
        : "";
    final name = product["name"]?.toString() ?? "Product";

    return InkWell(
      borderRadius: BorderRadius.circular(16),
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
                borderRadius: BorderRadius.circular(16),
              ),
              clipBehavior: Clip.antiAlias,
              child: image.isEmpty
                  ? const Icon(Icons.favorite_border)
                  : Image.network(
                      image,
                      fit: BoxFit.cover,
                      errorBuilder: (_, _, _) =>
                          const Icon(Icons.favorite_border),
                    ),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            name,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
          Text(
            _price(_num(product["price"])),
            style: const TextStyle(fontWeight: FontWeight.w800),
          ),
        ],
      ),
    );
  }
}

num _num(dynamic value) =>
    value is num ? value : num.tryParse(value?.toString() ?? "") ?? 0;

String _price(num value) => "${value.round()} F";
