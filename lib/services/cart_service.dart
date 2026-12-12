import "dart:math";

import "package:flutter/foundation.dart";
import "package:shared_preferences/shared_preferences.dart";

import "api_client.dart";
import "auth_service.dart";

class CartLine {
  CartLine.fromJson(Map<String, dynamic> json)
    : id = (json["_id"] ?? "").toString(),
      productId = (json["productId"] ?? "").toString(),
      name = (json["name"] ?? "Product").toString(),
      image = json["image"]?.toString() ?? "",
      price = _num(json["price"]),
      quantity = (_num(json["quantity"]).toInt()).clamp(1, 999).toInt(),
      variant = json["variant"]?.toString(),
      sellerListingId = json["sellerListingId"]?.toString(),
      storeName = json["storeName"]?.toString() ?? "",
      variantLabel = json["variantLabel"]?.toString() ?? "",
      variantAttributes = (json["variantAttributes"] is List)
          ? (json["variantAttributes"] as List)
                .whereType<Map<String, dynamic>>()
                .map((a) => CartVariantAttribute.fromJson(a))
                .toList()
          : <CartVariantAttribute>[];

  final String id;
  final String productId;
  final String name;
  final String image;
  final num price;
  final int quantity;
  final String? variant;
  final String? sellerListingId;
  final String storeName;
  final String variantLabel;
  final List<CartVariantAttribute> variantAttributes;
}

class CartVariantAttribute {
  CartVariantAttribute.fromJson(Map<String, dynamic> json)
    : code = (json["code"] ?? "").toString(),
      label = (json["label"] ?? "").toString(),
      value = (json["value"] ?? "").toString();

  final String code;
  final String label;
  final String value;
}

class CartService extends ChangeNotifier {
  CartService(this._api, this._auth) {
    _auth.addListener(_onAuthChanged);
    _lastUserId = _auth.user?.id;
  }

  static const _sessionKey = "novaorizon.cart.session";

  final ApiClient _api;
  final AuthService _auth;
  String? _lastUserId;

  List<CartLine> items = [];
  num subtotal = 0;
  num discount = 0;
  num shipping = 0;
  num total = 0;
  bool loading = false;
  String? error;

  int get count => items.fold(0, (sum, item) => sum + item.quantity);

  Future<void> initialize() async {
    final prefs = await SharedPreferences.getInstance();
    var sessionId = prefs.getString(_sessionKey);
    if (sessionId == null || sessionId.length < 10) {
      sessionId = _newSessionId();
      await prefs.setString(_sessionKey, sessionId);
    }
    _api.setCartSession(sessionId);
    await refresh();
  }

  void _onAuthChanged() {
    final id = _auth.user?.id;
    if (id == _lastUserId) return;
    _lastUserId = id;
    if (id != null) {
      _mergeGuestCart().then((_) => refresh());
    } else {
      refresh();
    }
  }

  Future<void> _mergeGuestCart() async {
    try {
      await _api.post("/api/cart/merge");
    } catch (_) {
      // Guest cart merge is best-effort.
    }
  }

  Future<void> refresh() async {
    loading = true;
    error = null;
    notifyListeners();
    try {
      final raw = await _api.get("/api/cart");
      _apply(raw);
    } on ApiException catch (e) {
      error = e.message;
    } catch (_) {
      error = "Could not load your cart.";
    } finally {
      loading = false;
      notifyListeners();
    }
  }

  Future<void> add({
    required String productId,
    String? variant,
    String? sellerListingId,
    int quantity = 1,
  }) async {
    await _run(
      () => _api.post(
        "/api/cart/items",
        body: {
          "productId": productId,
          "variant": variant,
          "sellerListingId": ?sellerListingId,
          "quantity": quantity,
        },
      ),
    );
  }

  Future<void> updateQuantity(String itemId, int quantity) async {
    if (quantity < 1) return;
    await _run(
      () => _api.patch("/api/cart/items/$itemId", body: {"quantity": quantity}),
    );
  }

  Future<void> remove(String itemId) async {
    await _run(() => _api.delete("/api/cart/items/$itemId"));
  }

  Future<void> clear() async {
    await _run(() => _api.delete("/api/cart"));
  }

  Future<void> _run(Future<dynamic> Function() action) async {
    loading = true;
    error = null;
    notifyListeners();
    try {
      final raw = await action();
      if (raw is Map<String, dynamic>) {
        _apply(raw);
      } else {
        await refresh();
      }
    } on ApiException catch (e) {
      error = e.message;
    } catch (_) {
      error = "Cart update failed.";
    } finally {
      loading = false;
      notifyListeners();
    }
  }

  void _apply(dynamic raw) {
    final cart = raw is Map<String, dynamic> ? raw : <String, dynamic>{};
    final list = cart["items"];
    items = list is List
        ? list.whereType<Map<String, dynamic>>().map(CartLine.fromJson).toList()
        : [];
    subtotal = _num(cart["subtotal"]);
    discount = _num(cart["discount"]);
    shipping = _num(cart["shippingCost"]);
    total = _num(cart["total"]);
  }

  @override
  void dispose() {
    _auth.removeListener(_onAuthChanged);
    super.dispose();
  }
}

num _num(dynamic value) {
  if (value is num) return value;
  return num.tryParse(value?.toString() ?? "") ?? 0;
}

String _newSessionId() {
  final random = Random.secure();
  final bytes = List<int>.generate(16, (_) => random.nextInt(256));
  return bytes.map((b) => b.toRadixString(16).padLeft(2, "0")).join();
}
