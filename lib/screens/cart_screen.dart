import "package:material_ui/material_ui.dart";

import "../cart_scope.dart";
import "../i18n/i18n.dart";
import "../services/app_settings.dart";
import "../services/cart_service.dart";
import "checkout_screen.dart";

class CartScreen extends StatelessWidget {
  const CartScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final cart = CartScope.of(context);
    final locale = normalizeLocale(AppSettingsScope.of(context).language);
    return Scaffold(
      appBar: AppBar(title: Text(tr(locale, "app.cart.title"))),
      body: RefreshIndicator(
        onRefresh: cart.refresh,
        child: cart.loading && cart.items.isEmpty
            ? const Center(child: CircularProgressIndicator())
            : cart.items.isEmpty
            ? ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                children: [
                  const SizedBox(height: 140),
                  const Icon(Icons.shopping_bag_outlined, size: 64),
                  const SizedBox(height: 12),
                  Center(child: Text(tr(locale, "app.cart.empty"))),
                ],
              )
            : ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(12, 16, 12, 16),
                children: [
                  if (cart.error != null)
                    Container(
                      margin: const EdgeInsets.only(bottom: 12),
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: Theme.of(context).colorScheme.errorContainer,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(cart.error!),
                    ),
                  for (final item in cart.items)
                    _CartTile(item: item, cart: cart, locale: locale),
                  const SizedBox(height: 20),
                  _totals(context, cart, locale),
                  const SizedBox(height: 16),
                  FilledButton(
                    onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute(builder: (_) => const CheckoutScreen()),
                    ),
                    child: Text(tr(locale, "app.cart.checkout")),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    tr(locale, "app.cart.paymentNote"),
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ),
      ),
    );
  }

  Widget _totals(BuildContext context, CartService cart, String locale) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 16, 12, 16),
        child: Column(
          children: [
            _line(tr(locale, "app.cart.subtotal"), _price(cart.subtotal)),
            if (cart.discount > 0)
              _line(tr(locale, "app.cart.discount"), "-${_price(cart.discount)}"),
            if (cart.shipping > 0) _line(tr(locale, "app.cart.shipping"), _price(cart.shipping)),
            const Divider(),
            _line(tr(locale, "app.cart.total"), _price(cart.total), bold: true),
          ],
        ),
      ),
    );
  }

  Widget _line(String label, String value, {bool bold = false}) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Row(
      children: [
        Expanded(child: Text(label)),
        Text(
          value,
          style: TextStyle(
            fontWeight: bold ? FontWeight.w800 : FontWeight.w500,
          ),
        ),
      ],
    ),
  );
}

class _CartTile extends StatelessWidget {
  const _CartTile({required this.item, required this.cart, required this.locale});

  final CartLine item;
  final CartService cart;
  final String locale;

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.all(10),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 76,
              height: 76,
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(10),
              ),
              clipBehavior: Clip.antiAlias,
              child: item.image.isEmpty
                  ? const Icon(Icons.image_not_supported_outlined)
                  : Image.network(
                      item.image,
                      fit: BoxFit.cover,
                      errorBuilder: (_, _, _) =>
                          const Icon(Icons.image_not_supported_outlined),
                    ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    item.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  if (item.variantAttributes.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 3),
                      child: Text(
                        item.variantAttributes
                            .map((a) => "${a.label}: ${a.value}")
                            .join(" · "),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ),
                  if (item.storeName.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 3),
                      child: Row(
                        children: [
                          Icon(
                            Icons.storefront_outlined,
                            size: 14,
                            color: Theme.of(context).colorScheme.primary,
                          ),
                          const SizedBox(width: 4),
                          Expanded(
                            child: Text(
                              tr(locale, "app.cart.soldBy", vars: {"store": item.storeName}),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                          ),
                        ],
                      ),
                    ),
                  const SizedBox(height: 6),
                  Text(
                    _price(item.price),
                    style: const TextStyle(fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        onPressed: item.quantity <= 1
                            ? null
                            : () => cart.updateQuantity(
                                item.id,
                                item.quantity - 1,
                              ),
                        icon: const Icon(Icons.remove, size: 18),
                      ),
                      Text("${item.quantity}"),
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        onPressed: () =>
                            cart.updateQuantity(item.id, item.quantity + 1),
                        icon: const Icon(Icons.add, size: 18),
                      ),
                      const Spacer(),
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        onPressed: () => cart.remove(item.id),
                        icon: const Icon(Icons.delete_outline),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

String _price(num value) {
  final rounded = value.round().toString();
  return "${rounded.replaceAllMapped(RegExp(r"\B(?=(\d{3})+(?!\d))"), (_) => " ")} F";
}
