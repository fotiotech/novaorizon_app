import "package:material_ui/material_ui.dart";
import "package:url_launcher/url_launcher.dart";

import "../services/api_client.dart";

class OrderDetailScreen extends StatefulWidget {
  const OrderDetailScreen({
    super.key,
    required this.orderNumber,
    required this.api,
    this.initialOperator,
    this.startPaymentOnOpen = false,
  });

  final String orderNumber;
  final ApiClient api;
  final String? initialOperator;
  final bool startPaymentOnOpen;

  @override
  State<OrderDetailScreen> createState() => _OrderDetailScreenState();
}

class _OrderDetailScreenState extends State<OrderDetailScreen>
    with WidgetsBindingObserver {
  bool _loading = true;
  bool _refreshing = false;
  bool _openingPayment = false;
  bool _loadingInvoice = false;
  bool _submittingCancellation = false;
  bool _submittingReturn = false;
  bool _paymentLaunched = false;
  bool _didAutoStartPayment = false;
  String? _error;
  String? _paymentError;
  String? _paymentNotice;
  String? _cancellationError;
  String? _cancellationNotice;
  String? _returnError;
  String? _returnNotice;
  late String _selectedOperator;
  Map<String, dynamic>? _order;

  @override
  void initState() {
    super.initState();
    _selectedOperator = widget.initialOperator ?? "CM_ORANGEMONEY";
    WidgetsBinding.instance.addObserver(this);
    _load();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed &&
        _paymentLaunched &&
        !_refreshing) {
      _paymentLaunched = false;
      Future<void>.delayed(const Duration(milliseconds: 800), () {
        if (mounted) _load(refresh: true);
      });
    }
  }

  Future<void> _load({bool refresh = false}) async {
    if (refresh && _order != null) {
      setState(() => _refreshing = true);
    } else {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      final raw = await widget.api.get(
        "/api/checkout/orders/${Uri.encodeComponent(widget.orderNumber)}",
      );
      if (!mounted) return;
      final shouldAutoStartPayment =
          widget.startPaymentOnOpen &&
          !_didAutoStartPayment &&
          raw is Map<String, dynamic> &&
          raw["paymentStatus"] != "paid";
      if (shouldAutoStartPayment) _didAutoStartPayment = true;
      setState(() {
        _order = raw is Map<String, dynamic> ? raw : null;
        _loading = false;
        _refreshing = false;
        _error = _order == null ? "Order not found." : null;
        if (_order?["paymentStatus"] == "paid") {
          _paymentError = null;
          _paymentNotice = "Payment confirmed.";
        }
      });
      if (shouldAutoStartPayment) {
        await _startMobileMoneyPayment(_selectedOperator);
      }
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.message;
        _loading = false;
        _refreshing = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _error = "Could not load this order. Check your connection and retry.";
        _loading = false;
        _refreshing = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final order = _order;
    return Scaffold(
      appBar: AppBar(
        title: Text("Order ${widget.orderNumber}"),
        actions: [
          IconButton(
            tooltip: "Refresh order",
            onPressed: _loading || _refreshing
                ? null
                : () => _load(refresh: true),
            icon: _refreshing
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.refresh),
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : order == null
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      _error ?? "Order not found",
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 12),
                    FilledButton.icon(
                      onPressed: () => _load(),
                      icon: const Icon(Icons.refresh),
                      label: const Text("Try again"),
                    ),
                  ],
                ),
              ),
            )
          : RefreshIndicator(
              onRefresh: () => _load(refresh: true),
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(12, 16, 12, 28),
                children: [
                  _statusCard(context, order),
                  const SizedBox(height: 12),
                  if (_showCancellationCard(order)) ...[
                    _cancellationCard(context, order),
                    const SizedBox(height: 12),
                  ],
                  if (order["paymentMethod"] == "MobileMoney") ...[
                    _paymentCard(context, order),
                    const SizedBox(height: 12),
                  ],
                  _detailsCard(context, order),
                  const SizedBox(height: 12),
                  _shippingCard(context, order),
                  const SizedBox(height: 12),
                  if (order["sellerFulfillments"] is List &&
                      (order["sellerFulfillments"] as List).isNotEmpty) ...[
                    _storeAllocationCard(context, order),
                    const SizedBox(height: 12),
                  ],
                  _itemsCard(context, order),
                  const SizedBox(height: 12),
                  _totalsCard(context, order),
                  if (const {"paid", "refunded"}.contains(
                    order["paymentStatus"]?.toString(),
                  )) ...[
                    const SizedBox(height: 12),
                    _invoiceCard(context),
                  ],
                  if (_events(order["statusHistory"]).isNotEmpty) ...[
                    const SizedBox(height: 12),
                    _historyCard(context, order["statusHistory"]),
                  ],
                  if (_showReturnCard(order)) ...[
                    const SizedBox(height: 12),
                    _returnCard(context, order),
                  ],
                ],
              ),
            ),
    );
  }

  Future<void> _openInvoice() async {
    if (_loadingInvoice) return;
    setState(() => _loadingInvoice = true);
    try {
      final raw = await widget.api.get(
        "/api/checkout/orders/${Uri.encodeComponent(widget.orderNumber)}/invoice",
      );
      if (!mounted) return;
      final invoice = raw is Map<String, dynamic>
          ? raw
          : <String, dynamic>{};
      await showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        builder: (_) => _InvoiceSheet(invoice: invoice),
      );
    } on ApiException catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(error.message)));
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text("Could not open the invoice.")),
      );
    } finally {
      if (mounted) setState(() => _loadingInvoice = false);
    }
  }

  Widget _invoiceCard(BuildContext context) {
    return Card(
      child: ListTile(
        leading: const Icon(Icons.description_outlined),
        title: const Text("Invoice"),
        subtitle: const Text("View the invoice for this order."),
        trailing: _loadingInvoice
            ? const SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : const Icon(Icons.chevron_right_rounded),
        onTap: _loadingInvoice ? null : _openInvoice,
      ),
    );
  }

  Widget _paymentCard(BuildContext context, Map<String, dynamic> order) {
    final status = order["paymentStatus"]?.toString() ?? "pending";
    final terminal = const {"paid", "refunded", "cancelled"}.contains(status);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              "Mobile money payment",
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            Text(
              status == "paid"
                  ? "Your payment is confirmed."
                  : "Pay ${_price(_num(order["total"]))} to complete this order.",
            ),
            if (!terminal) ...[
              const SizedBox(height: 8),
              DropdownButtonFormField<String>(
                key: ValueKey(_selectedOperator),
                initialValue: _selectedOperator,
                decoration: const InputDecoration(
                  labelText: "Mobile money operator",
                ),
                items: _mobileMoneyOperators
                    .map(
                      (operator) => DropdownMenuItem(
                        value: operator["code"],
                        child: Text(operator["label"]!),
                      ),
                    )
                    .toList(),
                onChanged: _openingPayment
                    ? null
                    : (value) {
                        if (value != null) {
                          setState(() {
                            _selectedOperator = value;
                            _paymentError = null;
                          });
                        }
                      },
              ),
              const SizedBox(height: 12),
              FilledButton.icon(
                onPressed: _openingPayment
                    ? null
                    : () => _startMobileMoneyPayment(_selectedOperator),
                icon: _openingPayment
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.open_in_browser),
                label: Text(
                  _openingPayment
                      ? "Preparing payment…"
                      : "Pay with ${_operatorName(_selectedOperator)}",
                ),
              ),
            ],
            if (_paymentNotice != null) ...[
              const SizedBox(height: 10),
              Text(
                _paymentNotice!,
                style: TextStyle(color: Theme.of(context).colorScheme.primary),
              ),
            ],
            if (_paymentError != null) ...[
              const SizedBox(height: 10),
              Text(
                _paymentError!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _storeAllocationCard(
    BuildContext context,
    Map<String, dynamic> order,
  ) {
    final groups = (order["sellerFulfillments"] as List)
        .map((entry) => _map(entry))
        .toList();
    final colors = Theme.of(context).colorScheme;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              "Store deliveries & allocations",
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 4),
            Text(
              "Store totals include delivery fees.",
              style: TextStyle(color: colors.onSurfaceVariant, fontSize: 12),
            ),
            const SizedBox(height: 10),
            for (final group in groups) ...[
              if (group != groups.first) const Divider(height: 20),
              Builder(
                builder: (context) {
                  final payment = _map(group["payment"]);
                  final isCod =
                      (payment["method"]?.toString() ?? "")
                          .toLowerCase()
                          .replaceAll(RegExp(r"[^a-z]"), "") ==
                      "cashondelivery";
                  final returnStatus = group["returnStatus"]?.toString();
                  final returnMessage = switch (returnStatus) {
                    "approved_for_return" => "Return approved. The store will refund you after it verifies the returned items.",
                    "seller_refund_due" =>
                      "Returned items verified. Your ${isCod ? "COD " : ""}refund is due.",
                    "refunded" =>
                      "The store recorded your ${isCod ? "cash " : ""}refund.",
                    _ => null,
                  };
                  final isRefunded = returnStatus == "refunded";

                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          CircleAvatar(
                            radius: 17,
                            backgroundColor: colors.primaryContainer,
                            child: Icon(
                              Icons.storefront_outlined,
                              size: 17,
                              color: colors.primary,
                            ),
                          ),
                          const SizedBox(width: 9),
                          Expanded(
                            child: Text(
                              group["sellerName"]
                                          ?.toString()
                                          .trim()
                                          .isNotEmpty ==
                                      true
                                  ? group["sellerName"].toString()
                                  : "Store",
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          _statusChip(
                            context,
                            "Delivery",
                            group["status"]?.toString() ?? "unknown",
                          ),
                        ],
                      ),
                      const SizedBox(height: 9),
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              "${isCod ? "COD amount" : "Store allocation"} · ${_price(_num(payment["amount"] ?? group["codAmount"]))}",
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          Text(
                            "${_price(_num(group["deliveryFee"]))} delivery",
                            style: TextStyle(
                              color: colors.onSurfaceVariant,
                              fontSize: 12,
                            ),
                          ),
                        ],
                      ),
                      if (returnMessage != null) ...[
                        const SizedBox(height: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 8,
                          ),
                          decoration: BoxDecoration(
                            color: isRefunded
                                ? colors.primaryContainer.withValues(
                                    alpha: 0.45,
                                  )
                                : colors.tertiaryContainer.withValues(
                                    alpha: 0.55,
                                  ),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Text(
                            returnMessage,
                            style: TextStyle(
                              color: isRefunded
                                  ? colors.onPrimaryContainer
                                  : colors.onTertiaryContainer,
                              fontSize: 12,
                            ),
                          ),
                        ),
                      ],
                    ],
                  );
                },
              ),
            ],
          ],
        ),
      ),
    );
  }

  Future<void> _startMobileMoneyPayment(String operator) async {
    if (_order?["paymentStatus"] == "paid") return;
    setState(() {
      _openingPayment = true;
      _paymentError = null;
      _paymentNotice = null;
    });
    try {
      final raw = await widget.api.post(
        "/api/checkout/orders/${Uri.encodeComponent(widget.orderNumber)}/pay",
        body: {"operator": operator},
      );
      final paymentUrl = raw is Map ? raw["paymentUrl"]?.toString() : null;
      final uri = paymentUrl == null ? null : Uri.tryParse(paymentUrl);
      if (uri == null ||
          uri.scheme != "https" ||
          uri.host != "api.monetbil.com") {
        throw const ApiException(
          "The payment provider returned an invalid link.",
        );
      }
      _paymentLaunched = true;
      final launched = await launchUrl(
        uri,
        mode: LaunchMode.externalApplication,
      );
      if (!mounted) return;
      if (!launched) {
        _paymentLaunched = false;
        setState(() {
          _paymentError = "Could not open the payment page. Try again.";
        });
      } else {
        setState(() {
          _paymentNotice = "Complete payment in the browser, then return here to refresh your order.";
        });
      }
    } on ApiException catch (e) {
      if (mounted) setState(() => _paymentError = e.message);
    } catch (_) {
      if (mounted) {
        setState(
          () => _paymentError = "Could not start the mobile money payment.",
        );
      }
    } finally {
      if (mounted) setState(() => _openingPayment = false);
    }
  }

  bool _showReturnCard(Map<String, dynamic> order) {
    final status = _normalizeStatus(order["orderStatus"]?.toString());
    return status == "delivered" ||
        status == "return_requested" ||
        status == "returned" ||
        _present(order["returnReason"]);
  }

  Widget _returnCard(BuildContext context, Map<String, dynamic> order) {
    final status = _normalizeStatus(order["orderStatus"]?.toString());
    final paymentStatus = order["paymentStatus"]?.toString();
    final canRequest = status == "delivered" && paymentStatus == "paid";
    final reason = order["returnReason"]?.toString().trim() ?? "";
    final wasDeclined =
        status == "delivered" &&
        _events(order["statusHistory"]).any(
          (event) =>
              event["status"]?.toString() == "delivered" &&
              event["note"]?.toString().toLowerCase().contains(
                    "return request rejected",
                  ) ==
                  true,
        );
    final requestStatus = switch (status) {
      "return_requested" when order["returnStatus"] == "approved_for_return" =>
        "Return approved",
      "return_requested" => "Waiting for review",
      "returned" when order["returnStatus"] == "items_verified" =>
        "Items verified · refund due",
      "returned" when order["returnStatus"] == "refunded" => "Refund completed",
      "returned" => "Return received",
      "delivered" when wasDeclined => "Request declined",
      "delivered" when canRequest => "Eligible to request",
      _ => null,
    };

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const Icon(Icons.assignment_return_outlined),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    "Returns",
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                if (requestStatus != null)
                  Chip(
                    visualDensity: VisualDensity.compact,
                    label: Text(requestStatus),
                  ),
              ],
            ),
            if (status == "return_requested") ...[
              const SizedBox(height: 4),
              Text(
                order["returnStatus"] == "approved_for_return"
                    ? "Your return was approved. The store will refund you after it receives and verifies the returned items."
                    : "Your return request is with our team. We’ll update you after it’s reviewed.",
              ),
            ] else if (status == "returned") ...[
              const SizedBox(height: 4),
              Text(
                order["returnStatus"] == "refunded"
                    ? "Your ${_price(_num(order["refundAmount"]))} refund has been completed."
                    : "The returned items were verified. Your ${_price(_num(order["refundAmount"]))} refund is now due.",
              ),
            ] else if (wasDeclined) ...[
              const SizedBox(height: 4),
              const Text("Your previous return request was declined."),
            ] else if (canRequest) ...[
              const SizedBox(height: 4),
              const Text(
                "You can request a return for this delivered order. Tell us why and our team will review it.",
              ),
            ],
            if (reason.isNotEmpty) ...[
              const SizedBox(height: 10),
              Text(
                wasDeclined ? "Previous request" : "Request reason",
                style: Theme.of(context).textTheme.labelLarge,
              ),
              const SizedBox(height: 3),
              Text(reason),
            ],
            if (_returnNotice != null) ...[
              const SizedBox(height: 10),
              Text(
                _returnNotice!,
                style: TextStyle(color: Theme.of(context).colorScheme.primary),
              ),
            ],
            if (_returnError != null) ...[
              const SizedBox(height: 10),
              Text(
                _returnError!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ],
            if (canRequest) ...[
              const SizedBox(height: 12),
              FilledButton.icon(
                onPressed: _submittingReturn ? null : _requestReturn,
                icon: _submittingReturn
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.assignment_return_outlined),
                label: Text(
                  _submittingReturn ? "Submitting…" : "Request return",
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Future<void> _requestReturn() async {
    final reasonController = TextEditingController();
    final formKey = GlobalKey<FormState>();
    final reason = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text("Request a return"),
        content: Form(
          key: formKey,
          child: TextFormField(
            controller: reasonController,
            autofocus: true,
            minLines: 3,
            maxLines: 5,
            maxLength: 1000,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(
              labelText: "Reason for return",
              hintText: "Tell us why you’d like to return this order",
              alignLabelWithHint: true,
            ),
            validator: (value) => value == null || value.trim().isEmpty
                ? "Please enter a reason."
                : null,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text("Cancel"),
          ),
          FilledButton(
            onPressed: () {
              if (formKey.currentState?.validate() ?? false) {
                Navigator.of(dialogContext).pop(reasonController.text.trim());
              }
            },
            child: const Text("Submit request"),
          ),
        ],
      ),
    );
    reasonController.dispose();
    if (reason == null || !mounted) return;

    setState(() {
      _submittingReturn = true;
      _returnError = null;
      _returnNotice = null;
    });
    try {
      await widget.api.post(
        "/api/checkout/orders/${Uri.encodeComponent(widget.orderNumber)}/return",
        body: {"reason": reason},
      );
      if (!mounted) return;
      setState(() {
        _returnNotice =
            "Return request submitted. It’s now waiting for review.";
      });
      await _load(refresh: true);
    } on ApiException catch (e) {
      if (mounted) setState(() => _returnError = e.message);
    } catch (_) {
      if (mounted) {
        setState(
          () =>
              _returnError = "Could not submit your return request. Try again.",
        );
      }
    } finally {
      if (mounted) setState(() => _submittingReturn = false);
    }
  }

  bool _canCancelOrder(Map<String, dynamic> order) {
    final status = _normalizeStatus(order["orderStatus"]?.toString());
    final inventoryStatus = order["inventoryStatus"]?.toString();
    final paymentStatus = order["paymentStatus"]?.toString();
    return const {"pending", "confirmed", "processing"}.contains(status) &&
        !const {"processing", "shortage"}.contains(inventoryStatus) &&
        !const {"cancelled", "refunded"}.contains(paymentStatus);
  }

  bool _showCancellationCard(Map<String, dynamic> order) =>
      _canCancelOrder(order) ||
      _normalizeStatus(order["orderStatus"]?.toString()) == "cancelled";

  Widget _cancellationCard(BuildContext context, Map<String, dynamic> order) {
    final status = _normalizeStatus(order["orderStatus"]?.toString());
    final canCancel = _canCancelOrder(order);
    final isPaid = order["paymentStatus"] == "paid";
    final refundStatus = order["refundStatus"]?.toString() ?? "pending";
    final refundComplete =
        refundStatus == "completed" || order["paymentStatus"] == "refunded";
    final refundPending = isPaid && !refundComplete && refundStatus != "failed";
    final refundProcessing = refundStatus == "processing";
    final refundFailed = refundStatus == "failed";
    final cancellationStatus = !isPaid
        ? "Cancelled"
        : refundComplete
        ? "Refund completed"
        : refundFailed
        ? "Refund needs attention"
        : refundProcessing
        ? "Refund processing"
        : "Refund pending";

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const Icon(Icons.cancel_outlined),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    status == "cancelled" ? "Cancellation" : "Cancel order",
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                if (status == "cancelled")
                  Chip(
                    visualDensity: VisualDensity.compact,
                    label: Text(cancellationStatus),
                  ),
              ],
            ),
            if (status == "cancelled") ...[
              const SizedBox(height: 4),
              if (refundPending)
                Text(
                  [
                    "Your",
                    _price(
                      _num(order["refundAmount"]) > 0
                          ? order["refundAmount"]
                          : order["total"],
                    ),
                    "refund is pending. We’ll notify you when it’s processed.",
                  ].join(" "),
                )
              else if (refundProcessing)
                Text(
                  [
                    "Your",
                    _price(_num(order["refundAmount"])),
                    "refund is being processed.",
                  ].join(" "),
                )
              else if (refundComplete)
                Text(
                  [
                    "Your",
                    _price(
                      _num(order["refundAmount"]) > 0
                          ? order["refundAmount"]
                          : order["total"],
                    ),
                    "refund has been processed.",
                  ].join(" "),
                )
              else if (refundFailed)
                const Text(
                  "We couldn’t complete the refund. Please contact support for help.",
                )
              else
                const Text(
                  "This order was cancelled and will not be processed.",
                ),
              if (_present(order["cancellationReason"])) ...[
                const SizedBox(height: 10),
                Text("Reason", style: Theme.of(context).textTheme.labelLarge),
                const SizedBox(height: 3),
                Text(order["cancellationReason"].toString()),
              ],
              if (_date(order["cancelledAt"]) != "—") ...[
                const SizedBox(height: 6),
                Text(
                  ["Cancelled", _date(order["cancelledAt"])].join(" "),
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ] else ...[
              const SizedBox(height: 4),
              Text(
                isPaid
                    ? [
                        "You can cancel before the order ships. Your",
                        _price(_num(order["total"])),
                        "refund will be marked pending until it’s processed.",
                      ].join(" ")
                    : "You can cancel this order before it ships. It won’t be processed and there’s no payment to refund.",
              ),
              if (const {
                "processing",
                "shortage",
              }.contains(order["inventoryStatus"]?.toString())) ...[
                const SizedBox(height: 8),
                const Text(
                  "Order preparation is underway. Contact support if you need to cancel.",
                ),
              ],
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: canCancel && !_submittingCancellation
                    ? _requestCancellation
                    : null,
                icon: _submittingCancellation
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.cancel_outlined),
                label: Text(
                  _submittingCancellation ? "Cancelling…" : "Cancel order",
                ),
              ),
            ],
            if (_cancellationNotice != null) ...[
              const SizedBox(height: 10),
              Text(
                _cancellationNotice!,
                style: TextStyle(color: Theme.of(context).colorScheme.primary),
              ),
            ],
            if (_cancellationError != null) ...[
              const SizedBox(height: 10),
              Text(
                _cancellationError!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Future<void> _requestCancellation() async {
    final reasonController = TextEditingController();
    final formKey = GlobalKey<FormState>();
    final reason = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text("Cancel this order?"),
        content: Form(
          key: formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                _order?["paymentStatus"] == "paid"
                    ? "The order will stop processing. Any refund will be tracked on the order and in your notifications."
                    : "The order will stop processing and no payment will be due.",
              ),
              const SizedBox(height: 14),
              TextFormField(
                controller: reasonController,
                autofocus: true,
                minLines: 2,
                maxLines: 4,
                maxLength: 1000,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(
                  labelText: "Reason for cancellation",
                  alignLabelWithHint: true,
                ),
                validator: (value) => value == null || value.trim().isEmpty
                    ? "Please enter a reason."
                    : null,
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text("Keep order"),
          ),
          FilledButton(
            onPressed: () {
              if (formKey.currentState?.validate() ?? false) {
                Navigator.of(dialogContext).pop(reasonController.text.trim());
              }
            },
            child: const Text("Confirm cancellation"),
          ),
        ],
      ),
    );
    reasonController.dispose();
    if (reason == null || !mounted) return;

    setState(() {
      _submittingCancellation = true;
      _cancellationError = null;
      _cancellationNotice = null;
    });
    try {
      final encodedOrderNumber = Uri.encodeComponent(widget.orderNumber);
      await widget.api.post(
        "/api/checkout/orders/$encodedOrderNumber/cancel",
        body: {"reason": reason},
      );
      if (!mounted) return;
      setState(() {
        _cancellationNotice = _order?["paymentStatus"] == "paid"
            ? "Order cancelled. Your refund is pending and will be updated here."
            : "Order cancelled. It won’t be processed.";
      });
      await _load(refresh: true);
    } on ApiException catch (e) {
      if (mounted) setState(() => _cancellationError = e.message);
    } catch (_) {
      if (mounted) {
        setState(
          () => _cancellationError = "Could not cancel this order. Try again.",
        );
      }
    } finally {
      if (mounted) setState(() => _submittingCancellation = false);
    }
  }

  Widget _statusCard(BuildContext context, Map<String, dynamic> order) {
    final orderStatus = _normalizeStatus(order["orderStatus"]?.toString());
    final shippingStatus =
        _map(order["shipment"])["status"]?.toString() ??
        order["shippingStatus"]?.toString() ??
        "pending";
    final paymentStatus = order["paymentStatus"]?.toString() ?? "pending";
    final terminal = const {
      "cancelled",
      "returned",
      "return_requested",
    }.contains(orderStatus);
    final step = _steps.indexOf(orderStatus);

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                _statusChip(context, "Order", orderStatus),
                _statusChip(context, "Payment", paymentStatus),
                _statusChip(context, "Shipping", shippingStatus),
              ],
            ),
            const SizedBox(height: 18),
            if (!terminal && step >= 0) ...[
              Text(
                "Order progress",
                style: Theme.of(context).textTheme.titleSmall,
              ),
              const SizedBox(height: 12),
              LinearProgressIndicator(
                value: step / (_steps.length - 1),
                minHeight: 6,
                borderRadius: BorderRadius.circular(8),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  for (var index = 0; index < _steps.length; index++)
                    Expanded(
                      child: Text(
                        _stepLabels[index],
                        textAlign: index == 0
                            ? TextAlign.left
                            : index == _steps.length - 1
                            ? TextAlign.right
                            : TextAlign.center,
                        style: Theme.of(context).textTheme.labelSmall?.copyWith(
                          color: index <= step
                              ? Theme.of(context).colorScheme.primary
                              : Theme.of(context).colorScheme.onSurfaceVariant,
                          fontWeight: index == step ? FontWeight.w700 : null,
                        ),
                      ),
                    ),
                ],
              ),
            ] else if (orderStatus == "return_requested")
              const Text("Your return request is waiting for review.")
            else if (orderStatus == "cancelled")
              const Text("This order was cancelled and will not be processed.")
            else if (terminal)
              Text(
                "This order is ${orderStatus.replaceAll("_", " ")}.",
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
          ],
        ),
      ),
    );
  }

  Widget _detailsCard(BuildContext context, Map<String, dynamic> order) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              "Order details",
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 12),
            _detailRow("Placed", _date(order["createdAt"], includeTime: true)),
            _detailRow(
              "Payment method",
              _paymentMethod(order["paymentMethod"]),
            ),
            _detailRow("Payment status", _label(order["paymentStatus"])),
            if (_date(order["paidAt"]) != "—")
              _detailRow("Paid on", _date(order["paidAt"])),
          ],
        ),
      ),
    );
  }

  Widget _shippingCard(BuildContext context, Map<String, dynamic> order) {
    final address = _map(order["shippingAddress"]);
    final shipment = _map(order["shipment"]);
    final carrier = shipment["carrier"] ?? address["carrier"];
    final tracking = shipment["trackingNumber"]?.toString();
    final method = shipment["shippingMethod"]?.toString();

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.local_shipping_outlined),
                const SizedBox(width: 8),
                Text(
                  "Shipping",
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ],
            ),
            const SizedBox(height: 12),
            Text(_address(address)),
            if (_present(carrier)) _detailRow("Carrier", _label(carrier)),
            if (_present(method)) _detailRow("Service", _label(method)),
            _detailRow(
              "Shipping status",
              _label(shipment["status"] ?? order["shippingStatus"]),
            ),
            if (_present(tracking)) _detailRow("Tracking number", tracking!),
            if (_date(shipment["shippedAt"] ?? order["shippingDate"]) != "—")
              _detailRow(
                "Shipped",
                _date(shipment["shippedAt"] ?? order["shippingDate"]),
              ),
            if (_date(shipment["deliveredAt"] ?? order["deliveryDate"]) != "—")
              _detailRow(
                "Delivered",
                _date(shipment["deliveredAt"] ?? order["deliveryDate"]),
              ),
          ],
        ),
      ),
    );
  }

  Widget _itemsCard(BuildContext context, Map<String, dynamic> order) {
    final items = _items(order["products"]);
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text("Items", style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            for (final item in items)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(item["name"]?.toString() ?? "Item"),
                subtitle: Text(
                  "Qty ${item["quantity"] ?? 1}"
                  "${_present(item["variantLabel"]) ? " · ${item["variantLabel"]}" : ""}",
                ),
                trailing: Text(
                  _price(_num(item["price"]) * _num(item["quantity"])),
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
              ),
            if (items.isEmpty) const Text("No item details available."),
          ],
        ),
      ),
    );
  }

  Widget _totalsCard(BuildContext context, Map<String, dynamic> order) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            _detailRow("Subtotal", _price(_num(order["subtotal"]))),
            if (_num(order["discount"]) > 0)
              _detailRow("Discount", "−${_price(_num(order["discount"]))}"),
            _detailRow("Shipping", _price(_num(order["shippingCost"]))),
            if (_num(order["tax"]) > 0)
              _detailRow("Tax", _price(_num(order["tax"]))),
            const Divider(height: 22),
            _detailRow("Total", _price(_num(order["total"])), strong: true),
          ],
        ),
      ),
    );
  }

  Widget _historyCard(BuildContext context, dynamic rawEvents) {
    final events = _events(rawEvents).reversed.toList();
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              "Status history",
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 12),
            for (final event in events)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      Icons.circle,
                      size: 9,
                      color: Theme.of(context).colorScheme.primary,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(_label(event["status"])),
                          Text(
                            [
                              _date(event["at"], includeTime: true),
                              if (_present(event["note"]))
                                event["note"].toString(),
                            ].join(" · "),
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _statusChip(BuildContext context, String title, String value) {
    final normalized = _normalizeStatus(value);
    final color = switch (normalized) {
      "delivered" || "paid" => Colors.green,
      "cancelled" ||
      "failed" ||
      "returned" => Theme.of(context).colorScheme.error,
      "shipped" || "in transit" => Colors.indigo,
      "cod_pending" => Colors.deepOrange,
      _ => Theme.of(context).colorScheme.primary,
    };
    return Chip(
      avatar: Icon(Icons.circle, size: 10, color: color),
      label: Text("$title: ${_label(value)}"),
      visualDensity: VisualDensity.compact,
    );
  }

  Widget _detailRow(
    String label,
    String value, {
    bool strong = false,
  }) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Text(
            label,
            style: strong ? const TextStyle(fontWeight: FontWeight.w700) : null,
          ),
        ),
        const SizedBox(width: 12),
        Flexible(
          child: Text(
            value,
            textAlign: TextAlign.end,
            style: strong ? const TextStyle(fontWeight: FontWeight.w800) : null,
          ),
        ),
      ],
    ),
  );
}

const List<String> _steps = ["pending", "processing", "shipped", "delivered"];
const List<String> _stepLabels = [
  "Placed",
  "Processing",
  "Shipped",
  "Delivered",
];

String _normalizeStatus(String? status) {
  final value = (status ?? "pending").toLowerCase();
  return switch (value) {
    "in transit" => "shipped",
    "completed" => "delivered",
    "confirmed" => "processing",
    _ => value,
  };
}

String _label(dynamic value) {
  final text = value?.toString().trim() ?? "";
  if (text.isEmpty) return "—";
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

String _paymentMethod(dynamic value) {
  switch (value?.toString()) {
    case "CashOnDelivery":
      return "Cash on delivery";
    case "MobileMoney":
      return "Mobile money";
    default:
      return _label(value);
  }
}

String _address(Map address) {
  final parts = [
    address["street"],
    address["city"],
    address["region"],
    address["country"],
  ].where(_present).map((part) => part.toString().trim()).toList();
  return parts.isEmpty ? "—" : parts.join(", ");
}

String _date(dynamic value, {bool includeTime = false}) {
  if (value == null) return "—";
  final parsed = value is DateTime
      ? value
      : DateTime.tryParse(value.toString());
  if (parsed == null) return "—";
  final local = parsed.toLocal();
  final date =
      "${local.day.toString().padLeft(2, "0")}/"
      "${local.month.toString().padLeft(2, "0")}/${local.year}";
  if (!includeTime) return date;
  return "$date ${local.hour.toString().padLeft(2, "0")}:"
      "${local.minute.toString().padLeft(2, "0")}";
}

List<Map<String, dynamic>> _items(dynamic raw) => raw is List
    ? raw.whereType<Map<String, dynamic>>().toList()
    : <Map<String, dynamic>>[];

List<Map<String, dynamic>> _events(dynamic raw) => raw is List
    ? raw.whereType<Map<String, dynamic>>().toList()
    : <Map<String, dynamic>>[];

Map _map(dynamic value) => value is Map ? value : const {};

bool _present(dynamic value) =>
    value != null && value.toString().trim().isNotEmpty;

num _num(dynamic value) =>
    value is num ? value : num.tryParse(value?.toString() ?? "") ?? 0;

String _price(num value) => "${value.round()} CFA";

const List<Map<String, String>> _mobileMoneyOperators = [
  {"code": "CM_ORANGEMONEY", "label": "Orange Money"},
  {"code": "CM_MTNMOBILEMONEY", "label": "MTN Mobile Money"},
  {"code": "CM_EUMM", "label": "Express Union"},
];

String _operatorName(String code) => _mobileMoneyOperators.firstWhere(
  (operator) => operator["code"] == code,
  orElse: () => const {"label": "Mobile money"},
)["label"]!;

class _InvoiceSheet extends StatelessWidget {
  const _InvoiceSheet({required this.invoice});

  final Map<String, dynamic> invoice;

  @override
  Widget build(BuildContext context) {
    final products = invoice["products"] is List
        ? (invoice["products"] as List).whereType<Map>().toList()
        : const <Map>[];
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.7,
      maxChildSize: 0.95,
      builder: (context, scrollController) => ListView(
        controller: scrollController,
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 28),
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  "Invoice ${invoice["invoiceNumber"] ?? ""}",
                  style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800),
                ),
              ),
              IconButton(
                onPressed: () => Navigator.of(context).pop(),
                icon: const Icon(Icons.close_rounded),
              ),
            ],
          ),
          Text("Order ${invoice["orderNumber"] ?? ""}"),
          const SizedBox(height: 12),
          if (invoice["issuedAt"] != null) Text("Issued ${_invoiceDate(invoice["issuedAt"])}"),
          const Divider(height: 28),
          for (final product in products)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Text("${product["quantity"] ?? 1} x ${product["name"] ?? "Item"}"),
                  ),
                  Text(_price(_num(product["price"]) * _num(product["quantity"]))),
                ],
              ),
            ),
          const Divider(height: 28),
          _InvoiceRow("Subtotal", _price(_num(invoice["subtotal"]))),
          _InvoiceRow("Tax", _price(_num(invoice["tax"]))),
          _InvoiceRow("Shipping", _price(_num(invoice["shippingCost"]))),
          _InvoiceRow("Discount", "-${_price(_num(invoice["discount"]))}"),
          _InvoiceRow("Total", _price(_num(invoice["total"])), bold: true),
          if ((invoice["paymentMethod"] ?? "").toString().isNotEmpty) ...[
            const SizedBox(height: 10),
            Text("Payment method: ${invoice["paymentMethod"]}"),
          ],
          if ((invoice["email"] ?? "").toString().isNotEmpty) ...[
            const SizedBox(height: 4),
            Text("Billed to: ${invoice["email"]}"),
          ],
        ],
      ),
    );
  }
}

class _InvoiceRow extends StatelessWidget {
  const _InvoiceRow(this.label, this.value, {this.bold = false});

  final String label;
  final String value;
  final bool bold;

  @override
  Widget build(BuildContext context) {
    final style = bold
        ? const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)
        : null;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          Expanded(child: Text(label, style: style)),
          Text(value, style: style),
        ],
      ),
    );
  }
}

String _invoiceDate(dynamic value) {
  final parsed = value is DateTime ? value : DateTime.tryParse(value?.toString() ?? "");
  if (parsed == null) return "";
  final local = parsed.toLocal();
  return "${local.day.toString().padLeft(2, "0")}/"
      "${local.month.toString().padLeft(2, "0")}/${local.year}";
}
