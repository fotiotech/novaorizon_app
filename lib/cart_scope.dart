import "package:material_ui/material_ui.dart";

import "services/cart_service.dart";

class CartScope extends InheritedNotifier<CartService> {
  const CartScope({super.key, required super.notifier, required super.child});

  static CartService of(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<CartScope>();
    assert(scope != null, "CartScope was not found above this context.");
    return scope!.notifier!;
  }
}
