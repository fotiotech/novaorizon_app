import "package:material_ui/material_ui.dart";

import "../auth_scope.dart";
import "../cart_scope.dart";
import "cart_screen.dart";
import "order_detail_screen.dart";

class MyOrdersScreen extends StatefulWidget {
  const MyOrdersScreen({super.key, required this.onSignIn});

  final VoidCallback onSignIn;

  @override
  State<MyOrdersScreen> createState() => _MyOrdersScreenState();
}

class _MyOrdersScreenState extends State<MyOrdersScreen> {
  Future<dynamic>? _orders;
  String? _loadedUserId;
  String? _reorderingOrderNumber;

  void _refresh() {
    final auth = AuthScope.of(context);
    setState(() => _orders = auth.api.get("/api/checkout/orders?limit=50"));
  }

  Future<void> _reorder(Map<String, dynamic> order) async {
    final orderNumber = order["orderNumber"]?.toString() ?? "";
    final rawItems = order["products"];
    if (rawItems is! List || rawItems.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text("This order has no items to reorder.")),
      );
      return;
    }

    final auth = AuthScope.of(context);
    final cart = CartScope.of(context);
    setState(() => _reorderingOrderNumber = orderNumber);
    try {
      final checks = await Future.wait(
        rawItems.whereType<Map<String, dynamic>>().map(
          (item) => _checkReorderItem(auth.api, item),
        ),
      );
      if (!mounted) return;

      final notes = <String>[];
      var addedLines = 0;
      var addedUnits = 0;
      for (final check in checks) {
        if (check.issue != null) {
          notes.add("${check.name}: ${check.issue}");
          continue;
        }

        final alreadyInCart = cart.items
            .where(
              (item) =>
                  item.productId == check.productId &&
                  item.variant == check.variantId,
            )
            .fold(0, (total, item) => total + item.quantity);
        final remaining = (check.available - alreadyInCart)
            .clamp(0, 9999)
            .toInt();
        if (remaining == 0) {
          notes.add(
            "${check.name}: no additional units are available${alreadyInCart > 0 ? " (already in cart)" : ""}.",
          );
          continue;
        }

        final quantity = check.requestedQuantity.clamp(1, remaining).toInt();
        await cart.add(
          productId: check.productId,
          variant: check.variantId,
          quantity: quantity,
        );
        if (!mounted) return;
        if (cart.error != null) {
          notes.add("${check.name}: ${cart.error}");
          continue;
        }

        addedLines++;
        addedUnits += quantity;
        if (quantity < check.requestedQuantity) {
          notes.add(
            "${check.name}: only $quantity of ${check.requestedQuantity} ordered units are currently available; added $quantity.",
          );
        }
        if (check.previousPrice > 0 &&
            check.currentPrice != check.previousPrice) {
          notes.add(
            "${check.name}: price changed from ${_price(check.previousPrice)} to ${_price(check.currentPrice)} per item.",
          );
        }
      }
      if (!mounted) return;
      await _showReorderResult(addedLines, addedUnits, notes);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text("Could not check this order. Please try again."),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _reorderingOrderNumber = null);
    }
  }

  Future<_ReorderCheck> _checkReorderItem(
    dynamic api,
    Map<String, dynamic> item,
  ) async {
    final rawProductId = item["productId"];
    final productId = rawProductId is Map
        ? (rawProductId["_id"] ?? rawProductId["id"] ?? "").toString()
        : rawProductId?.toString() ?? "";
    final name = item["name"]?.toString().trim().isNotEmpty == true
        ? item["name"].toString()
        : "Product";
    final requested = (_number(item["quantity"]).toInt()).clamp(1, 99).toInt();
    final rawVariant = item["variantId"]?.toString().trim();
    final variantId = rawVariant == null || rawVariant.isEmpty
        ? null
        : rawVariant;
    final variantLabel = item["variantLabel"]?.toString().trim() ?? "";
    if (productId.isEmpty) {
      return _ReorderCheck.issue(name, "product details are missing.");
    }

    try {
      final raw = await api.get(
        "/api/catalog/products/${Uri.encodeComponent(productId)}",
      );
      final product = _asProduct(raw);
      if (product == null) {
        return _ReorderCheck.issue(name, "product details are unavailable.");
      }
      final variants = product["variants"] is List
          ? (product["variants"] as List).whereType<Map<String, dynamic>>()
          : const <Map<String, dynamic>>[];
      Map<String, dynamic>? variant;
      if (variantId != null) {
        for (final candidate in variants) {
          final identity =
              candidate["variantId"] ??
              candidate["_id"] ??
              candidate["sku"] ??
              candidate["value"];
          if (identity?.toString() == variantId) {
            variant = candidate;
            break;
          }
        }
        if (variant == null) {
          return _ReorderCheck.issue(
            name,
            "the selected variant is no longer available.",
          );
        }
      } else if (variantLabel.isNotEmpty && variants.isNotEmpty) {
        return _ReorderCheck.issue(
          name,
          "the original variant could not be identified.",
        );
      }

      final quantity = _number(variant?["quantity"] ?? product["quantity"])
          .toInt();
      final reserved = _number(variant?["reserved"] ?? product["reserved"])
          .toInt();
      final available = (quantity - reserved).clamp(0, 9999).toInt();
      if (available == 0) {
        return _ReorderCheck.issue(name, "out of stock.");
      }
      final variantPrice = _number(variant?["price"]);
      final currentPrice = variantPrice > 0
          ? variantPrice
          : _number(product["price"] ?? product["listPrice"]);
      if (currentPrice <= 0) {
        return _ReorderCheck.issue(name, "a current price is unavailable.");
      }
      return _ReorderCheck(
        productId: productId,
        name: name,
        variantId: variantId,
        requestedQuantity: requested,
        available: available,
        previousPrice: _number(item["price"]),
        currentPrice: currentPrice,
      );
    } catch (error) {
      return _ReorderCheck.issue(
        name,
        error.toString().isEmpty ? "could not be checked." : error.toString(),
      );
    }
  }

  Future<void> _showReorderResult(
    int addedLines,
    int addedUnits,
    List<String> notes,
  ) async {
    final viewCart = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text("Reorder checked"),
        content: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                addedLines == 0
                    ? "No items were added to your cart."
                    : "Added $addedUnits ${addedUnits == 1 ? "item" : "items"} "
                          "across $addedLines ${addedLines == 1 ? "product" : "products"} "
                          "using current prices.",
              ),
              if (notes.isNotEmpty) ...[
                const SizedBox(height: 12),
                const Text(
                  "Needs your attention",
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 6),
                for (final note in notes)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Text("• $note"),
                  ),
              ],
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text("Done"),
          ),
          if (addedLines > 0)
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text("View cart"),
            ),
        ],
      ),
    );
    if (viewCart == true && mounted) {
      Navigator.of(context)
          .push(MaterialPageRoute(builder: (_) => const CartScreen()));
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final auth = AuthScope.of(context);
    final userId = auth.user?.id;
    if (userId != _loadedUserId) {
      _loadedUserId = userId;
      _orders = userId == null
          ? null
          : auth.api.get("/api/checkout/orders?limit=50");
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = AuthScope.of(context);
    if (!auth.isAuthenticated) {
      return Scaffold(
        appBar: AppBar(title: const Text("My orders")),
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.receipt_long_outlined, size: 48),
              const SizedBox(height: 12),
              const Text("Sign in to see your orders."),
              const SizedBox(height: 12),
              FilledButton(
                onPressed: widget.onSignIn,
                child: const Text("Sign in"),
              ),
            ],
          ),
        ),
      );
    }
    return Scaffold(
      appBar: AppBar(
        title: const Text("My orders"),
        actions: [
          IconButton(
            tooltip: "Refresh orders",
            onPressed: _refresh,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: FutureBuilder<dynamic>(
        future: _orders,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError) {
            return Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text("Could not load your orders."),
                  TextButton(
                    onPressed: () => setState(
                      () => _orders = auth.api.get(
                        "/api/checkout/orders?limit=50",
                      ),
                    ),
                    child: const Text("Try again"),
                  ),
                ],
              ),
            );
          }
          final data = snapshot.data;
          final orders = data is Map<String, dynamic> && data["orders"] is List
              ? (data["orders"] as List)
                    .whereType<Map<String, dynamic>>()
                    .toList()
              : <Map<String, dynamic>>[];
          if (orders.isEmpty) {
            return const Center(child: Text("Your orders will appear here."));
          }
          return ListView.separated(
            padding: const EdgeInsets.all(12),
            itemCount: orders.length,
            separatorBuilder: (_, _) => const SizedBox(height: 8),
            itemBuilder: (context, index) {
              final order = orders[index];
              final number = order["orderNumber"]?.toString() ?? "";
              final isReordering = _reorderingOrderNumber == number;
              return Card(
                child: Column(
                  children: [
                    ListTile(
                      leading: const CircleAvatar(
                        child: Icon(Icons.receipt_long_outlined),
                      ),
                      title: Text(number.isEmpty ? "Order" : number),
                      subtitle: Text(
                        "${_label(order["orderStatus"])} · ${_price(order["total"])}\n"
                        "${_label(order["paymentStatus"])} · ${_date(order["createdAt"])}",
                      ),
                      isThreeLine: true,
                      trailing: const Icon(Icons.chevron_right),
                      onTap: number.isEmpty
                          ? null
                          : () => Navigator.of(context).push(
                              MaterialPageRoute(
                                builder: (_) => OrderDetailScreen(
                                  orderNumber: number,
                                  api: auth.api,
                                ),
                              ),
                            ),
                    ),
                    Align(
                      alignment: Alignment.centerRight,
                      child: Padding(
                        padding: const EdgeInsets.only(right: 8, bottom: 4),
                        child: TextButton.icon(
                          onPressed:
                              _reorderingOrderNumber != null || number.isEmpty
                              ? null
                              : () => _reorder(order),
                          icon: isReordering
                              ? const SizedBox(
                                  width: 16,
                                  height: 16,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : const Icon(Icons.replay_rounded),
                          label: Text(
                            isReordering ? "Checking items" : "Reorder",
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              );
            },
          );
        },
      ),
    );
  }
}

Map<String, dynamic>? _asProduct(dynamic raw) {
  if (raw is Map<String, dynamic>) return raw;
  if (raw is Map && raw["data"] is Map) {
    return Map<String, dynamic>.from(raw["data"] as Map);
  }
  return null;
}

num _number(dynamic value) =>
    value is num ? value : num.tryParse(value?.toString() ?? "") ?? 0;

String _price(dynamic value) {
  final amount = _number(value);
  return "${amount.round()} F";
}

String _label(dynamic value) {
  final text = value?.toString().trim() ?? "";
  if (text.isEmpty) return "Processing";
  return text
      .replaceAll("_", " ")
      .split(" ")
      .map(
        (part) => part.isEmpty
            ? part
            : "${part[0].toUpperCase()}${part.substring(1)}",
      )
      .join(" ");
}

String _date(dynamic value) {
  final parsed = value == null ? null : DateTime.tryParse(value.toString());
  if (parsed == null) return "Date unavailable";
  final local = parsed.toLocal();
  return "${local.day.toString().padLeft(2, "0")}/"
      "${local.month.toString().padLeft(2, "0")}/${local.year}";
}

class _ReorderCheck {
  const _ReorderCheck({
    this.productId = "",
    required this.name,
    this.variantId,
    this.requestedQuantity = 0,
    this.available = 0,
    this.previousPrice = 0,
    this.currentPrice = 0,
    this.issue,
  });

  const _ReorderCheck.issue(String name, String issue)
    : this(name: name, issue: issue);

  final String productId;
  final String name;
  final String? variantId;
  final int requestedQuantity;
  final int available;
  final num previousPrice;
  final num currentPrice;
  final String? issue;
}
