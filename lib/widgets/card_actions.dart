import "package:material_ui/material_ui.dart";

import "../auth_scope.dart";
import "../cart_scope.dart";
import "../services/api_client.dart";

class CardLikeButton extends StatefulWidget {
  const CardLikeButton({super.key, required this.productId});

  final String productId;

  @override
  State<CardLikeButton> createState() => _CardLikeButtonState();
}

class _CardLikeButtonState extends State<CardLikeButton> {
  bool _liked = false;
  int _count = 0;
  bool _busy = false;
  bool _initialized = false;

  @override
  void didUpdateWidget(covariant CardLikeButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.productId != widget.productId) {
      _liked = false;
      _count = 0;
      _load();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_initialized) return;
    _initialized = true;
    _load();
  }

  Future<void> _load() async {
    final api = AuthScope.of(context).api;
    final productId = widget.productId;
    try {
      final raw = await api.get("/api/events/likes?ids=$productId");
      final state = raw is Map<String, dynamic> ? raw[productId] : null;
      if (!mounted || widget.productId != productId ||
          state is! Map<String, dynamic>) {
        return;
      }
      setState(() {
        _liked = state["liked"] == true;
        _count = (state["count"] as num?)?.toInt() ?? 0;
      });
    } catch (_) {
      // Non-critical.
    }
  }

  Future<void> _toggle() async {
    final auth = AuthScope.of(context);
    if (auth.user == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text("Sign in to like products.")),
      );
      return;
    }
    setState(() => _busy = true);
    try {
      final raw = await auth.api.post(
        "/api/events/toggle-like",
        body: {"itemId": widget.productId},
      );
      if (!mounted) return;
      if (raw is Map<String, dynamic>) {
        setState(() {
          _liked = raw["liked"] == true;
          _count = (raw["count"] as num?)?.toInt() ?? _count;
        });
      }
    } on ApiException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.message)));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white.withValues(alpha: 0.94),
      borderRadius: BorderRadius.circular(99),
      elevation: 2,
      child: InkWell(
        borderRadius: BorderRadius.circular(99),
        onTap: _busy ? null : _toggle,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 7),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                _liked ? Icons.favorite : Icons.favorite_border,
                size: 18,
                color: _liked ? Colors.red : const Color(0xFF07305E),
              ),
              if (_count > 0) ...[
                const SizedBox(width: 4),
                Text(
                  "$_count",
                  style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF07305E),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class QuickAddButton extends StatefulWidget {
  const QuickAddButton({super.key, required this.productId});

  final String productId;

  @override
  State<QuickAddButton> createState() => _QuickAddButtonState();
}

class _QuickAddButtonState extends State<QuickAddButton> {
  bool _busy = false;

  Future<void> _add() async {
    if (_busy) return;
    setState(() => _busy = true);
    final cart = CartScope.of(context);
    await cart.add(productId: widget.productId, quantity: 1);
    if (!mounted) return;
    setState(() => _busy = false);
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(cart.error ?? "Added to cart")));
  }

  @override
  Widget build(BuildContext context) {
    final inCart = CartScope.of(context).items
        .any((line) => line.productId == widget.productId);
    return Material(
      color: inCart ? const Color(0xFF059669) : const Color(0xFF07305E),
      shape: const CircleBorder(),
      elevation: 2,
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: inCart || _busy ? null : _add,
        child: SizedBox(
          width: 36,
          height: 36,
          child: _busy
              ? const Padding(
                  padding: EdgeInsets.all(9),
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: Colors.white,
                  ),
                )
              : Icon(
                  inCart ? Icons.check : Icons.shopping_cart_outlined,
                  size: 18,
                  color: Colors.white,
                ),
        ),
      ),
    );
  }
}
