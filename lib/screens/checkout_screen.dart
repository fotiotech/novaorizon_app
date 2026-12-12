import "dart:async";

import "package:material_ui/material_ui.dart";

import "../auth_scope.dart";
import "../cart_scope.dart";
import "../config.dart";
import "../services/auth_service.dart";
import "../services/cart_service.dart";
import "order_detail_screen.dart";

class CheckoutScreen extends StatefulWidget {
  const CheckoutScreen({super.key});

  @override
  State<CheckoutScreen> createState() => _CheckoutScreenState();
}

class _CheckoutScreenState extends State<CheckoutScreen> {
  final _formKey = GlobalKey<FormState>();
  final _first = TextEditingController();
  final _last = TextEditingController();
  final _email = TextEditingController();
  final _phone = TextEditingController();
  final _mobileMoneyPhone = TextEditingController();
  final _street = TextEditingController();
  final _city = TextEditingController();
  final _region = TextEditingController();
  final _country = TextEditingController(text: "Cameroon");
  final _addressLabel = TextEditingController(text: "Delivery address");
  final _postalCode = TextEditingController();
  final _promoCode = TextEditingController();
  bool _submitting = false;
  bool _prefilled = false;
  bool _loadingSavedAddresses = false;
  bool _loadingPaymentMethods = false;
  bool _hasEditedAddress = false;
  bool _saveAddressToProfile = false;
  bool _savePaymentMethodToProfile = false;
  bool _hasEditedPaymentDetails = false;
  bool _loadingCarriers = true;
  bool _loadingShipping = false;
  bool _promoLoading = false;
  bool _promoPreviewLoading = false;
  String _paymentMethod = "CashOnDelivery";
  String _mobileMoneyOperator = "CM_ORANGEMONEY";
  List<Map<String, dynamic>> _carriers = [];
  List<Map<String, dynamic>> _savedAddresses = [];
  List<Map<String, dynamic>> _savedPaymentMethods = [];
  final Map<String, Map<String, dynamic>> _productDetails = {};
  final List<String> _appliedPromoCodes = [];
  String? _selectedAddressId;
  String? _selectedPaymentMethodId;
  String? _savedAddressError;
  String? _promoError;
  String? _promoPreviewError;
  Map<String, dynamic>? _promotionResult;
  String? _carrierId;
  num? _shippingCost;
  String? _deliveryTime;
  String? _carrierError;
  String? _shippingError;
  Timer? _quoteTimer;
  int _quoteGeneration = 0;
  int _promoPreviewGeneration = 0;
  String? _error;
  _MarketplaceDelivery _sellerDelivery = _MarketplaceDelivery.empty;

  bool get _hasSellerOffers => _sellerDelivery.listedLineCount > 0;
  bool get _sellerOnlyCart =>
      _hasSellerOffers && _sellerDelivery.legacyLineCount == 0;
  bool get _mixedSellerCart =>
      _hasSellerOffers && _sellerDelivery.legacyLineCount > 0;
  bool get _onlinePaymentsAvailable =>
      AppConfig.onlinePaymentsEnabled && !_loadingCarriers && !_hasSellerOffers;
  num get _shippingTotal =>
      _sellerDelivery.shippingCost +
      (_sellerDelivery.legacyLineCount > 0 ? (_shippingCost ?? 0) : 0);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_prefilled) return;
    _prefilled = true;
    final user = AuthScope.of(context).user;
    final parts = (user?.displayName ?? "").split(RegExp(r"\s+"));
    if (parts.isNotEmpty) _first.text = parts.first;
    if (parts.length > 1) _last.text = parts.sublist(1).join(" ");
    if (user?.email != null) _email.text = user!.email;
    _loadCarriers();
    if (user != null) {
      unawaited(_loadSavedAddresses());
      unawaited(_loadSavedPaymentMethods());
      unawaited(_loadCustomerPhone());
    }
  }

  Future<void> _loadCustomerPhone() async {
    try {
      final result = await AuthScope.of(context).api.get("/api/users/me");
      if (!mounted || _phone.text.trim().isNotEmpty || result is! Map) return;
      final phone = result["phone"];
      if (phone is! Map) return;
      final e164 = phone["e164"]?.toString().trim() ?? "";
      final number = phone["number"]?.toString().trim() ?? "";
      final countryCode = phone["countryCode"]?.toString().trim() ?? "";
      final value = e164.isNotEmpty ? e164 : "$countryCode$number".trim();
      if (value.isNotEmpty) _phone.text = value;
    } catch (_) {
      // The customer can enter a delivery number manually.
    }
  }

  @override
  void dispose() {
    _quoteTimer?.cancel();
    for (final c in [
      _first,
      _last,
      _email,
      _phone,
      _mobileMoneyPhone,
      _street,
      _city,
      _region,
      _country,
      _addressLabel,
      _postalCode,
      _promoCode,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _submit() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    if (_sellerDelivery.unavailableSellerLineCount > 0) {
      setState(
        () => _error = "A store offer in your cart is no longer available. Remove it and choose a current offer again.",
      );
      return;
    }
    if (_mixedSellerCart) {
      setState(
        () => _error = "Store offers and Novaorizon-managed items need separate checkouts for now.",
      );
      return;
    }
    if (_hasSellerOffers && _phone.text.trim().isEmpty) {
      setState(() => _error = "Enter a phone number for store delivery.");
      return;
    }
    if (_paymentMethod == "MobileMoney" && !_onlinePaymentsAvailable) {
      setState(
        () => _error = _hasSellerOffers
            ? "Store-listed items are paid for with cash on delivery."
            : "Online payment is not configured yet. Choose cash on delivery.",
      );
      return;
    }
    if (_paymentMethod == "MobileMoney" && _mobileMoneyOperator.isEmpty) {
      setState(() => _error = "Choose a supported mobile money operator.");
      return;
    }
    final cart = CartScope.of(context);
    if (cart.items.isEmpty) return;
    if (_sellerDelivery.legacyLineCount > 0 &&
        (_carrierId == null || _shippingCost == null)) {
      setState(() {
        _error = _shippingError ?? "Choose a carrier and calculate shipping.";
      });
      return;
    }
    setState(() {
      _submitting = true;
      _error = null;
    });
    try {
      final auth = AuthScope.of(context);
      final body = {
        "items": cart.items
            .map(
              (item) => {
                "productId": item.productId,
                "quantity": item.quantity,
                if (item.variant != null) "variant": item.variant,
                if (item.sellerListingId != null)
                  "sellerListingId": item.sellerListingId,
              },
            )
            .toList(),
        "paymentMethod": _paymentMethod,
        if (_sellerDelivery.legacyLineCount > 0) "carrierId": _carrierId,
        "shippingAddress": {
          "street": _street.text.trim(),
          "city": _city.text.trim(),
          "region": _region.text.trim(),
          "address": _street.text.trim(),
          "country": _country.text.trim(),
          "carrier": _sellerOnlyCart
              ? "Seller-coordinated delivery"
              : _selectedCarrier?["name"]?.toString(),
        },
        "billingAddress": {
          "street": _street.text.trim(),
          "city": _city.text.trim(),
          "region": _region.text.trim(),
          "address": _street.text.trim(),
          "country": _country.text.trim(),
        },
        if (_selectedAddressId != null) "billingAddressId": _selectedAddressId,
        "appliedCodes": _appliedPromoCodes,
        "guest": {
          "firstName": _first.text.trim(),
          "lastName": _last.text.trim(),
          "email": _email.text.trim(),
          "phone": _phone.text.trim(),
        },
        "phone": _phone.text.trim(),
        "customerPhone": _phone.text.trim(),
        if (_paymentMethod == "MobileMoney" && _selectedPaymentMethodId != null)
          "paymentMethodId": _selectedPaymentMethodId,
        if (_paymentMethod == "MobileMoney")
          "paymentPhone": _mobileMoneyPhone.text.replaceAll(RegExp(r"\D"), ""),
        "idempotencyKey":
            "app-${DateTime.now().millisecondsSinceEpoch}-${cart.count}",
      };
      final raw = await auth.api.post("/api/checkout/orders", body: body);
      final order = raw is Map<String, dynamic> && raw["order"] is Map
          ? raw["order"] as Map
          : raw;
      final number = order is Map ? order["orderNumber"]?.toString() : null;
      final total = order is Map ? _num(order["total"]) : 0;
      final saveWarnings = <String>[];
      if (mounted) {
        final addressSaveError = await _saveAddressIfRequested(auth);
        if (addressSaveError != null) saveWarnings.add(addressSaveError);
      }
      if (mounted) {
        final paymentSaveError = await _savePaymentMethodIfRequested(auth);
        if (paymentSaveError != null) saveWarnings.add(paymentSaveError);
      }
      final saveWarning = saveWarnings.isEmpty ? null : saveWarnings.join("\n");
      await cart.clear();
      if (!mounted) return;
      if (_paymentMethod == "MobileMoney" && number != null) {
        if (saveWarning != null) {
          ScaffoldMessenger.of(context)
              .showSnackBar(SnackBar(content: Text(saveWarning)));
        }
        Navigator.of(context).pushReplacement(
          MaterialPageRoute(
            builder: (_) => OrderDetailScreen(
              orderNumber: number,
              api: auth.api,
              initialOperator: _mobileMoneyOperator,
              startPaymentOnOpen: true,
            ),
          ),
        );
        return;
      }
      final paymentLabel = _paymentMethod == "MobileMoney"
          ? "Mobile money"
          : "Cash on delivery";
      final viewOrder = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text("Order placed"),
          content: Text(
            "Order ${number ?? "created"} was placed with $paymentLabel.\n"
            "Total: ${_price(total)}"
            "${saveWarning == null ? "" : "\n\n$saveWarning"}",
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text("Continue shopping"),
            ),
            if (number != null && number.isNotEmpty)
              FilledButton(
                onPressed: () => Navigator.of(dialogContext).pop(true),
                child: const Text("View order"),
              ),
            if (number == null || number.isEmpty)
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(false),
                child: const Text("Done"),
              ),
          ],
        ),
      );
      if (!mounted) return;
      if (viewOrder == true && number != null) {
        Navigator.of(context).pushReplacement(
          MaterialPageRoute(
            builder: (_) =>
                OrderDetailScreen(orderNumber: number, api: auth.api),
          ),
        );
      } else {
        Navigator.of(context).pop();
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = e is Exception ? e.toString() : "Checkout failed.";
        });
      }
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text("Checkout")),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 20),
          children: [
            _field(_first, "First name", required: true),
            _field(_last, "Last name", required: true),
            _field(
              _email,
              "Email",
              required: true,
              keyboard: TextInputType.emailAddress,
            ),
            _field(
              _phone,
              "Phone${_hasSellerOffers ? " for store delivery" : ""}",
              required: _hasSellerOffers,
              keyboard: TextInputType.phone,
            ),
            if (_loadingSavedAddresses)
              const Padding(
                padding: EdgeInsets.only(bottom: 12),
                child: ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                  title: Text("Loading saved addresses"),
                ),
              )
            else if (_savedAddresses.isNotEmpty)
              _savedAddressPicker()
            else if (_savedAddressError != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Text(
                  "Saved addresses couldn't load. Enter your delivery address below.",
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
            _field(
              _street,
              "Street address",
              required: true,
              onChanged: (_) => _markAddressEdited(),
            ),
            _field(
              _city,
              "City",
              required: true,
              onChanged: (_) {
                _markAddressEdited();
                _addressChanged();
              },
            ),
            _field(
              _region,
              "Region / State",
              required: true,
              onChanged: (_) {
                _markAddressEdited();
                _addressChanged();
              },
            ),
            _field(
              _country,
              "Country",
              required: true,
              onChanged: (_) => _markAddressEdited(),
            ),
            if (AuthScope.of(context).user != null &&
                _selectedAddressId == null) ...[
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                value: _saveAddressToProfile,
                title: const Text("Save this address to my profile"),
                subtitle: const Text("Reuse it for future orders"),
                controlAffinity: ListTileControlAffinity.leading,
                onChanged: (value) =>
                    setState(() => _saveAddressToProfile = value ?? false),
              ),
              if (_saveAddressToProfile) ...[
                _field(_addressLabel, "Address label", required: true),
                _field(_postalCode, "Postal code", required: true),
              ],
            ],
            const SizedBox(height: 4),
            _shippingSection(),
            const SizedBox(height: 12),
            _paymentSection(),
            const SizedBox(height: 12),
            _orderSummary(),
            if (_error != null) ...[
              const SizedBox(height: 12),
              Text(
                _error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ],
            const SizedBox(height: 20),
            FilledButton(
              onPressed:
                  _submitting ||
                      _loadingCarriers ||
                      _loadingShipping ||
                      _promoLoading ||
                      _promoPreviewLoading ||
                      (_paymentMethod == "MobileMoney" &&
                          _mobileMoneyOperator.isEmpty) ||
                      _shippingCost == null
                  ? null
                  : _submit,
              child: _submitting
                  ? const SizedBox(
                      height: 18,
                      width: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : Text(
                      _paymentMethod == "MobileMoney"
                          ? "Continue to mobile money"
                          : "Place order — Cash on delivery",
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _field(
    TextEditingController controller,
    String label, {
    bool required = false,
    TextInputType? keyboard,
    ValueChanged<String>? onChanged,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: TextFormField(
        controller: controller,
        keyboardType: keyboard,
        onChanged: onChanged,
        decoration: InputDecoration(labelText: label),
        validator: required
            ? (value) =>
                  (value == null || value.trim().isEmpty) ? "Required" : null
            : null,
      ),
    );
  }

  Future<String?> _saveAddressIfRequested(AuthService auth) async {
    if (!_saveAddressToProfile ||
        auth.user == null ||
        _selectedAddressId != null) {
      return null;
    }
    try {
      await auth.api.post(
        "/api/addresses",
        body: {
          "label": _addressLabel.text.trim(),
          "street": _street.text.trim(),
          "city": _city.text.trim(),
          "state": _region.text.trim(),
          "postalCode": _postalCode.text.trim(),
          "country": _country.text.trim(),
          "isDefault": !_savedAddresses.any(
            (address) => address["isDefault"] == true,
          ),
        },
      );
      return null;
    } catch (_) {
      return "Order placed, but the address couldn't be saved. You can add it from Profile.";
    }
  }

  Future<String?> _savePaymentMethodIfRequested(AuthService auth) async {
    if (!_savePaymentMethodToProfile ||
        auth.user == null ||
        _paymentMethod != "MobileMoney" ||
        _selectedPaymentMethodId != null) {
      return null;
    }
    final provider = _providerForOperator(_mobileMoneyOperator);
    if (provider == null) {
      return "Order placed, but the mobile money provider couldn't be saved.";
    }
    try {
      await auth.api.post(
        "/api/payment-methods",
        body: {
          "methodType": "MobileMoney",
          "details": {
            "phoneNumber": _mobileMoneyPhone.text.replaceAll(RegExp(r"\D"), ""),
            "provider": provider,
          },
        },
      );
      return null;
    } catch (_) {
      return "Order placed, but mobile money details couldn't be saved. You can add them from Profile.";
    }
  }

  Widget _savedAddressPicker() {
    const manualAddressValue = "__manual_address__";
    final selectedValue =
        _selectedAddressId != null &&
            _savedAddresses.any((address) => _id(address) == _selectedAddressId)
        ? _selectedAddressId!
        : manualAddressValue;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: DropdownButtonFormField<String>(
        key: ValueKey(selectedValue),
        initialValue: selectedValue,
        decoration: const InputDecoration(labelText: "Delivery address"),
        isExpanded: true,
        items: [
          const DropdownMenuItem(
            value: manualAddressValue,
            child: Text("Enter a different address"),
          ),
          ..._savedAddresses.map((address) {
            final id = _id(address);
            final label = address["label"]?.toString().trim();
            final title = label == null || label.isEmpty
                ? "Saved address"
                : label;
            final details =
                [address["street"], address["city"], address["state"]]
                    .where(
                      (part) =>
                          part != null && part.toString().trim().isNotEmpty,
                    )
                    .join(", ");
            return DropdownMenuItem(
              value: id,
              child: Text(
                "$title${address["isDefault"] == true ? " · Default" : ""}"
                "${details.isEmpty ? "" : " — $details"}",
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            );
          }),
        ],
        onChanged: (value) {
          if (value == null || value == manualAddressValue) {
            setState(() {
              _selectedAddressId = null;
              _hasEditedAddress = true;
              _saveAddressToProfile = false;
            });
            return;
          }
          Map<String, dynamic>? address;
          for (final savedAddress in _savedAddresses) {
            if (_id(savedAddress) == value) {
              address = savedAddress;
              break;
            }
          }
          if (address != null) _applySavedAddress(address);
        },
      ),
    );
  }

  Future<void> _loadSavedAddresses() async {
    setState(() {
      _loadingSavedAddresses = true;
      _savedAddressError = null;
    });
    try {
      final result = await AuthScope.of(context).api.get("/api/addresses");
      if (!mounted) return;
      final addresses = _addressList(result)
          .where((address) => _id(address).isNotEmpty)
          .toList();
      setState(() {
        _savedAddresses = addresses;
        _loadingSavedAddresses = false;
      });
      if (!_hasEditedAddress && addresses.isNotEmpty) {
        for (final address in addresses) {
          if (address["isDefault"] == true) {
            _applySavedAddress(address);
            break;
          }
        }
      }
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loadingSavedAddresses = false;
        _savedAddressError = "Could not load saved addresses.";
      });
    }
  }

  Future<void> _loadSavedPaymentMethods() async {
    setState(() => _loadingPaymentMethods = true);
    try {
      final result = await AuthScope.of(context).api
          .get("/api/payment-methods");
      if (!mounted) return;
      final methods = _addressList(result)
          .where(
            (method) =>
                method["methodType"] == "MobileMoney" &&
                _id(method).isNotEmpty &&
                method["details"] is Map &&
                (method["details"]["phoneNumber"]?.toString().trim() ?? "")
                    .isNotEmpty,
          )
          .toList();
      setState(() {
        _savedPaymentMethods = methods;
        _loadingPaymentMethods = false;
      });
      if (!_hasEditedPaymentDetails) {
        for (final method in methods) {
          if (method["isDefault"] == true) {
            _applySavedPaymentMethod(method);
            break;
          }
        }
      }
    } catch (_) {
      if (!mounted) return;
      setState(() => _loadingPaymentMethods = false);
    }
  }

  void _applySavedAddress(Map<String, dynamic> address) {
    setState(() {
      _selectedAddressId = _id(address);
      _street.text = address["street"]?.toString() ?? "";
      _city.text = address["city"]?.toString() ?? "";
      _region.text = (address["state"] ?? address["region"])?.toString() ?? "";
      _country.text = address["country"]?.toString() ?? "Cameroon";
      _hasEditedAddress = false;
      _saveAddressToProfile = false;
    });
    _addressChanged();
  }

  void _markAddressEdited() {
    _hasEditedAddress = true;
    if (_selectedAddressId != null) {
      setState(() => _selectedAddressId = null);
    }
  }

  static List<Map<String, dynamic>> _addressList(dynamic raw) {
    if (raw is List) return raw.whereType<Map<String, dynamic>>().toList();
    if (raw is Map) {
      final values = raw["items"] ?? raw["addresses"] ?? raw["data"];
      if (values is List) {
        return values.whereType<Map<String, dynamic>>().toList();
      }
    }
    return [];
  }

  Map<String, dynamic>? get _selectedSavedPaymentMethod {
    for (final method in _savedPaymentMethods) {
      if (_id(method) == _selectedPaymentMethodId) return method;
    }
    return null;
  }

  void _applySavedPaymentMethod(Map<String, dynamic> method) {
    final details = method["details"] as Map;
    setState(() {
      _selectedPaymentMethodId = _id(method);
      _mobileMoneyPhone.text = details["phoneNumber"]?.toString() ?? "";
      _mobileMoneyOperator = _operatorForProvider(
        details["provider"]?.toString(),
      );
      _hasEditedPaymentDetails = false;
      _savePaymentMethodToProfile = false;
    });
  }

  static String _operatorForProvider(String? provider) =>
      switch (provider?.trim().toLowerCase()) {
        "mtn" => "CM_MTNMOBILEMONEY",
        "orange" => "CM_ORANGEMONEY",
        "express union" => "CM_EUMM",
        _ => "",
      };

  static String? _providerForOperator(String operator) => switch (operator) {
    "CM_MTNMOBILEMONEY" => "MTN",
    "CM_ORANGEMONEY" => "Orange",
    "CM_EUMM" => "Express Union",
    _ => null,
  };

  Widget _savedPaymentMethodPicker() {
    if (_loadingPaymentMethods) {
      return const ListTile(
        contentPadding: EdgeInsets.zero,
        leading: SizedBox(
          width: 18,
          height: 18,
          child: CircularProgressIndicator(strokeWidth: 2),
        ),
        title: Text("Loading saved payment methods"),
      );
    }
    if (_savedPaymentMethods.isEmpty) return const SizedBox.shrink();

    const manualValue = "__manual_payment_method__";
    final selectedValue =
        _selectedPaymentMethodId != null &&
            _savedPaymentMethods.any(
              (method) => _id(method) == _selectedPaymentMethodId,
            )
        ? _selectedPaymentMethodId!
        : manualValue;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: DropdownButtonFormField<String>(
        key: ValueKey(selectedValue),
        initialValue: selectedValue,
        isExpanded: true,
        decoration: const InputDecoration(
          labelText: "Saved mobile money method",
        ),
        items: [
          const DropdownMenuItem(
            value: manualValue,
            child: Text("Enter a different number"),
          ),
          ..._savedPaymentMethods.map((method) {
            final details = method["details"] as Map;
            final provider = details["provider"]?.toString() ?? "Mobile money";
            final phone = details["phoneNumber"]?.toString() ?? "";
            final defaultLabel = method["isDefault"] == true
                ? " · Default"
                : "";
            final suffix = phone.length > 4
                ? phone.substring(phone.length - 4)
                : phone;
            return DropdownMenuItem(
              value: _id(method),
              child: Text(
                "$provider · •••• $suffix$defaultLabel",
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            );
          }),
        ],
        onChanged: (value) {
          if (value == null || value == manualValue) {
            setState(() {
              _selectedPaymentMethodId = null;
              _mobileMoneyPhone.clear();
              _mobileMoneyOperator = "CM_ORANGEMONEY";
              _hasEditedPaymentDetails = true;
              _savePaymentMethodToProfile = false;
            });
            return;
          }
          for (final method in _savedPaymentMethods) {
            if (_id(method) != value) continue;
            _applySavedPaymentMethod(method);
            break;
          }
        },
      ),
    );
  }

  void _mobileMoneyPhoneChanged() {
    _hasEditedPaymentDetails = true;
    if (_selectedPaymentMethodId != null) {
      setState(() => _selectedPaymentMethodId = null);
    }
  }

  Future<void> _loadCarriers() async {
    final api = AuthScope.of(context).api;
    final cartItems = CartScope.of(context).items.toList();
    try {
      final responses = await Future.wait<dynamic>([
        api.get("/api/catalog/carriers").catchError((_) => null),
        ...cartItems.map(
          (item) => api
              .get(
                "/api/catalog/products/${Uri.encodeComponent(item.productId)}",
              )
              .catchError((_) => null),
        ),
      ]);
      if (!mounted) return;

      final rawCarriers = responses.first;
      final allCarriers = rawCarriers is List
          ? rawCarriers.whereType<Map<String, dynamic>>().toList()
          : <Map<String, dynamic>>[];
      final productDetails = <String, Map<String, dynamic>>{};
      for (var i = 0; i < cartItems.length; i++) {
        final product = responses[i + 1];
        if (product is Map<String, dynamic>) {
          productDetails[cartItems[i].productId] = product;
        }
      }
      final sellerDelivery = _buildMarketplaceDelivery(
        cartItems,
        productDetails,
      );
      final productCarrierSets = cartItems
          .where(
            (item) => sellerDelivery.legacyItemIds.contains(_cartLineKey(item)),
          )
          .map((item) => _carrierIds(productDetails[item.productId]))
          .where((ids) => ids.isNotEmpty)
          .toList();
      Set<String>? allowedIds;
      for (final ids in productCarrierSets) {
        allowedIds = allowedIds == null
            ? ids.toSet()
            : allowedIds.intersection(ids.toSet());
      }
      final carriers = sellerDelivery.legacyLineCount == 0
          ? <Map<String, dynamic>>[]
          : allowedIds == null
          ? allCarriers
          : allCarriers
                .where((carrier) => allowedIds!.contains(_id(carrier)))
                .toList();
      setState(() {
        _sellerDelivery = sellerDelivery;
        _carriers = carriers;
        _productDetails
          ..clear()
          ..addAll(productDetails);
        _loadingCarriers = false;
        _carrierError = sellerDelivery.legacyLineCount > 0 && carriers.isEmpty
            ? "No carrier is available for all items in your cart."
            : null;
      });
      _addressChanged();
      unawaited(_refreshPromotionPreview());
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loadingCarriers = false;
        _carrierError = "Could not load delivery options. Try again later.";
      });
    }
  }

  static Set<String> _carrierIds(dynamic product) {
    final value = product is Map ? product["carrier"] : null;
    final values = value is List ? value : [value];
    return values
        .map((entry) {
          if (entry is Map) {
            return (entry["_id"] ?? entry["id"] ?? "").toString();
          }
          return entry?.toString() ?? "";
        })
        .where((id) => id.isNotEmpty)
        .toSet();
  }

  static String _id(Map<String, dynamic> carrier) =>
      (carrier["_id"] ?? carrier["id"] ?? "").toString();

  String get _quoteRegion =>
      (_region.text.trim().isNotEmpty ? _region.text : _city.text).trim();

  List<Map<String, dynamic>> _carriersForRegion() {
    final region = _quoteRegion.toLowerCase();
    if (region.isEmpty) return [];
    final matching = _carriers.where((carrier) {
      final regions = carrier["regionsServed"];
      return regions is! List ||
          regions.isEmpty ||
          regions.whereType<Map>().any(
            (entry) =>
                entry["region"]?.toString().trim().toLowerCase() == region,
          );
    }).toList();
    // Match the web checkout fallback: show available carriers with a notice
    // if none explicitly list this region, so the customer can confirm a quote.
    return matching.isEmpty ? _carriers : matching;
  }

  bool get _hasCarrierForRegion {
    final region = _quoteRegion.toLowerCase();
    if (region.isEmpty) return false;
    return _carriers.any((carrier) {
      final regions = carrier["regionsServed"];
      return regions is! List ||
          regions.isEmpty ||
          regions.whereType<Map>().any(
            (entry) =>
                entry["region"]?.toString().trim().toLowerCase() == region,
          );
    });
  }

  Map<String, dynamic>? get _selectedCarrier {
    for (final carrier in _carriersForRegion()) {
      if (_id(carrier) == _carrierId) return carrier;
    }
    return null;
  }

  void _addressChanged() {
    if (!mounted) return;
    _quoteGeneration++;
    if (_sellerDelivery.unavailableSellerLineCount > 0) {
      _quoteTimer?.cancel();
      setState(() {
        _carrierId = null;
        _loadingShipping = false;
        _shippingCost = null;
        _deliveryTime = null;
        _shippingError = null;
      });
      return;
    }
    if (_mixedSellerCart) {
      _quoteTimer?.cancel();
      setState(() {
        _carrierId = null;
        _loadingShipping = false;
        _shippingCost = null;
        _deliveryTime = null;
        _shippingError = null;
      });
      return;
    }
    if (_sellerOnlyCart) {
      _quoteTimer?.cancel();
      setState(() {
        _carrierId = null;
        _loadingShipping = false;
        _shippingCost = 0;
        _deliveryTime = null;
        _shippingError = null;
      });
      unawaited(_refreshPromotionPreview());
      return;
    }
    final options = _carriersForRegion();
    final selected = options.any((carrier) => _id(carrier) == _carrierId)
        ? _carrierId
        : (options.isEmpty ? null : _id(options.first));
    setState(() {
      _carrierId = selected;
      _loadingShipping = false;
      _shippingCost = null;
      _deliveryTime = null;
      _shippingError = options.isEmpty && _quoteRegion.isNotEmpty
          ? "No carrier serves $_quoteRegion. Check the region name."
          : null;
    });
    _quoteTimer?.cancel();
    if (selected != null) {
      _quoteTimer = Timer(
        const Duration(milliseconds: 450),
        _calculateShipping,
      );
    }
  }

  Future<void> _calculateShipping() async {
    final carrierId = _carrierId;
    final region = _quoteRegion;
    if (carrierId == null || region.isEmpty) return;
    final api = AuthScope.of(context).api;
    final generation = ++_quoteGeneration;
    setState(() {
      _loadingShipping = true;
      _shippingError = null;
    });
    try {
      final quote = await api.post(
        "/api/catalog/shipping/quote",
        body: {"carrierId": carrierId, "region": region},
      );
      if (!mounted || generation != _quoteGeneration) return;
      setState(() {
        _shippingCost = _num(quote is Map ? quote["shippingPrice"] : null);
        _deliveryTime = quote is Map
            ? quote["averageDeliveryTime"]?.toString()
            : null;
      });
      unawaited(_refreshPromotionPreview());
    } catch (e) {
      if (!mounted || generation != _quoteGeneration) return;
      setState(() {
        _shippingError = e is Exception
            ? e.toString()
            : "Could not calculate delivery cost.";
      });
    } finally {
      if (mounted && generation == _quoteGeneration) {
        setState(() => _loadingShipping = false);
      }
    }
  }

  Map<String, dynamic> _promotionCart(CartService cart) => {
    "items": cart.items.map((item) {
      final product = _productDetails[item.productId] ?? const {};
      final rawCategories =
          product["categoryId"] ??
          product["categories"] ??
          product["categoryIds"] ??
          const [];
      final rawBrand = product["brand"] ?? product["brandId"];
      return {
        "productId": item.productId,
        "quantity": item.quantity,
        "unitPrice": _sellerDelivery.priceFor(item),
        "categoryIds": _ids(rawCategories),
        if (_entityId(rawBrand).isNotEmpty) "brandId": _entityId(rawBrand),
      };
    }).toList(),
    "subtotal": _sellerDelivery.itemPrices.isEmpty
        ? cart.subtotal
        : _sellerDelivery.subtotal,
    "shippingCost": _shippingTotal,
  };

  static List<String> _ids(dynamic raw) {
    final values = raw is List
        ? raw
        : raw == null
        ? const []
        : [raw];
    return values.map(_entityId).where((id) => id.isNotEmpty).toSet().toList();
  }

  static String _entityId(dynamic value) {
    if (value is Map) {
      return (value["_id"] ?? value["id"] ?? "").toString();
    }
    return value?.toString() ?? "";
  }

  Future<void> _applyPromoCode() async {
    final code = _promoCode.text.trim().toUpperCase();
    if (code.isEmpty || _promoLoading) return;
    if (_appliedPromoCodes.contains(code)) {
      setState(() => _promoError = "This code is already applied.");
      return;
    }
    final cart = CartScope.of(context);
    if (cart.items.isEmpty) return;

    setState(() {
      _promoLoading = true;
      _promoError = null;
    });
    try {
      final auth = AuthScope.of(context);
      final result = await auth.api.post(
        "/api/checkout/promotions/validate",
        body: {
          "code": code,
          "cart": _promotionCart(cart),
          "ctx": {"customerId": auth.user?.id},
        },
      );
      if (!mounted) return;
      if (result is! Map || result["ok"] != true) {
        setState(() {
          _promoError = result is Map
              ? result["reason"]?.toString() ?? "This code can't be applied."
              : "This code can't be applied.";
        });
        return;
      }
      final codes = [..._appliedPromoCodes, code];
      setState(() {
        _appliedPromoCodes.add(code);
        _promoCode.clear();
        _promoError = null;
      });
      await _refreshPromotionPreview(codes: codes);
    } catch (e) {
      if (mounted) setState(() => _promoError = e.toString());
    } finally {
      if (mounted) setState(() => _promoLoading = false);
    }
  }

  void _removePromoCode(String code) {
    final codes = _appliedPromoCodes.where((item) => item != code).toList();
    setState(() {
      _appliedPromoCodes.remove(code);
      _promoError = null;
    });
    unawaited(_refreshPromotionPreview(codes: codes));
  }

  Future<void> _refreshPromotionPreview({List<String>? codes}) async {
    final cart = CartScope.of(context);
    if (cart.items.isEmpty) {
      if (mounted) {
        setState(() {
          _promotionResult = null;
          _promoPreviewLoading = false;
          _promoPreviewError = null;
        });
      }
      return;
    }
    final generation = ++_promoPreviewGeneration;
    setState(() {
      _promoPreviewLoading = true;
      _promoPreviewError = null;
    });
    try {
      final auth = AuthScope.of(context);
      final result = await auth.api.post(
        "/api/checkout/promotions/preview",
        body: {
          "cart": _promotionCart(cart),
          "codes": codes ?? List<String>.from(_appliedPromoCodes),
          "ctx": {"customerId": auth.user?.id},
        },
      );
      if (!mounted || generation != _promoPreviewGeneration) return;
      setState(() {
        _promotionResult = result is Map<String, dynamic> ? result : null;
        _promoPreviewLoading = false;
        _promoPreviewError = _promotionResult == null
            ? "Discount preview is unavailable. The server will recalculate your total when you place the order."
            : null;
      });
    } catch (_) {
      if (!mounted || generation != _promoPreviewGeneration) return;
      setState(() {
        _promotionResult = null;
        _promoPreviewLoading = false;
        _promoPreviewError = "Discount preview is unavailable. The server will recalculate your total when you place the order.";
      });
    }
  }

  Map<String, dynamic>? _previewForCode(String code) {
    final applied = _promotionResult?["applied"];
    if (applied is! List) return null;
    for (final promotion in applied.whereType<Map<String, dynamic>>()) {
      if (promotion["code"]?.toString().toUpperCase() == code) {
        return promotion;
      }
    }
    return null;
  }

  Widget _shippingSection() {
    if (_loadingCarriers) {
      return const ListTile(
        contentPadding: EdgeInsets.zero,
        leading: SizedBox(
          width: 20,
          height: 20,
          child: CircularProgressIndicator(strokeWidth: 2),
        ),
        title: Text("Loading delivery options"),
      );
    }
    if (_sellerDelivery.unavailableSellerLineCount > 0) {
      return _shippingMessage(
        "A store offer in your cart is no longer available. Remove that item and choose a current offer again.",
      );
    }
    if (_mixedSellerCart) {
      return _shippingMessage(
        "Store offers and Novaorizon-managed items need separate checkouts for now.",
      );
    }
    if (_sellerOnlyCart) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _shippingMessage(
            "Each store arranges delivery and collects cash when its package arrives.",
          ),
          for (final group in _sellerDelivery.groups)
            Card(
              margin: const EdgeInsets.only(top: 8),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(Icons.storefront_outlined),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            group.sellerName,
                            style: Theme.of(context).textTheme.titleSmall,
                          ),
                          Text(
                            "Estimated delivery: ${group.estimateDays} day(s)",
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                          if (group.deliveryRegions.isNotEmpty)
                            Text(
                              "Delivers to ${group.deliveryRegions.join(", ")}",
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                          if (group.deliveryInstructions.isNotEmpty)
                            Text(
                              group.deliveryInstructions,
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      group.deliveryFee > 0
                          ? _price(group.deliveryFee)
                          : "Free",
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                  ],
                ),
              ),
            ),
        ],
      );
    }
    final options = _carriersForRegion();
    if (_carrierError != null) return _shippingMessage(_carrierError!);
    if (_quoteRegion.isEmpty) {
      return _shippingMessage("Enter your region to see delivery options.");
    }
    if (options.isEmpty) {
      return _shippingMessage(
        _shippingError ?? "No carrier serves this region.",
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DropdownButtonFormField<String>(
          key: ValueKey(_carrierId),
          initialValue: options.any((carrier) => _id(carrier) == _carrierId)
              ? _carrierId
              : _id(options.first),
          decoration: const InputDecoration(labelText: "Delivery carrier"),
          items: options
              .map(
                (carrier) => DropdownMenuItem(
                  value: _id(carrier),
                  child: Text(carrier["name"]?.toString() ?? "Carrier"),
                ),
              )
              .toList(),
          onChanged: (value) {
            if (value == null) return;
            setState(() {
              _carrierId = value;
              _shippingCost = null;
              _deliveryTime = null;
            });
            _quoteTimer?.cancel();
            _quoteTimer = Timer(
              const Duration(milliseconds: 100),
              _calculateShipping,
            );
          },
        ),
        if (!_hasCarrierForRegion)
          _shippingMessage(
            "No carrier lists this region. Confirm delivery availability with the carrier before placing your order.",
          ),
        if (_loadingShipping)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 12),
            child: LinearProgressIndicator(),
          )
        else if (_shippingCost != null)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    _deliveryTime == null
                        ? "Delivery estimate"
                        : "Estimated delivery · $_deliveryTime",
                  ),
                ),
                Text(
                  _price(_shippingCost!),
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ],
            ),
          )
        else if (_shippingError != null)
          _shippingMessage(_shippingError!),
      ],
    );
  }

  Widget _shippingMessage(String message) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 10),
    child: Text(message, style: Theme.of(context).textTheme.bodySmall),
  );

  Widget _orderSummary() {
    final cart = CartScope.of(context);
    final shipping = _shippingTotal;
    final discount = _promotionResult == null
        ? cart.discount
        : _num(_promotionResult!["totalDiscount"]);
    final subtotal = _sellerDelivery.itemPrices.isEmpty
        ? cart.subtotal
        : _sellerDelivery.subtotal;
    final total = (subtotal + shipping - discount).clamp(0, double.infinity);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              "Order summary",
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 10),
            _promoCodeSection(cart),
            const SizedBox(height: 12),
            _summaryLine("Subtotal", _price(subtotal)),
            if (discount > 0) _summaryLine("Discount", "−${_price(discount)}"),
            _summaryLine(
              "Shipping",
              _shippingCost == null && !_sellerOnlyCart
                  ? "—"
                  : _price(shipping),
            ),
            const Divider(height: 20),
            _summaryLine("Estimated total", _price(total), strong: true),
          ],
        ),
      ),
    );
  }

  Widget _promoCodeSection(CartService cart) {
    final theme = Theme.of(context);
    final automaticPromotions = _promotionResult?["applied"] is List
        ? (_promotionResult!["applied"] as List)
              .whereType<Map<String, dynamic>>()
              .where(
                (promotion) =>
                    (promotion["code"]?.toString().trim() ?? "").isEmpty,
              )
              .toList()
        : <Map<String, dynamic>>[];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text("Promo code", style: theme.textTheme.titleSmall),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _promoCode,
                textCapitalization: TextCapitalization.characters,
                textInputAction: TextInputAction.done,
                onSubmitted: (_) => _applyPromoCode(),
                onChanged: (_) {
                  if (_promoError != null) {
                    setState(() => _promoError = null);
                  }
                },
                decoration: const InputDecoration(
                  labelText: "Enter promo code",
                  prefixIcon: Icon(Icons.local_offer_outlined),
                  isDense: true,
                ),
              ),
            ),
            const SizedBox(width: 8),
            SizedBox(
              height: 48,
              child: FilledButton(
                onPressed:
                    cart.items.isEmpty ||
                        _loadingCarriers ||
                        _loadingShipping ||
                        _promoLoading
                    ? null
                    : _applyPromoCode,
                child: _promoLoading
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Text("Apply"),
              ),
            ),
          ],
        ),
        if (_promoError != null) ...[
          const SizedBox(height: 6),
          Text(
            _promoError!,
            style: TextStyle(color: theme.colorScheme.error, fontSize: 12),
          ),
        ],
        if (_promoPreviewLoading) ...[
          const SizedBox(height: 8),
          const LinearProgressIndicator(),
        ],
        if (_promoPreviewError != null && _appliedPromoCodes.isNotEmpty) ...[
          const SizedBox(height: 6),
          Text(_promoPreviewError!, style: theme.textTheme.bodySmall),
        ],
        for (final code in _appliedPromoCodes)
          ListTile(
            contentPadding: EdgeInsets.zero,
            dense: true,
            leading: Icon(
              _previewForCode(code) == null
                  ? Icons.local_offer_outlined
                  : Icons.check_circle_outline,
              color: _previewForCode(code) == null
                  ? theme.colorScheme.onSurfaceVariant
                  : theme.colorScheme.primary,
            ),
            title: Text(code),
            subtitle: Text(
              _promoSubtitle(code),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
            trailing: IconButton(
              tooltip: "Remove $code",
              onPressed: _promoLoading || _promoPreviewLoading
                  ? null
                  : () => _removePromoCode(code),
              icon: const Icon(Icons.close),
            ),
          ),
        for (final promotion in automaticPromotions)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              "${promotion["label"] ?? promotion["name"] ?? "Promotion"} · "
              "−${_price(promotion["discount"])}",
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.primary,
              ),
            ),
          ),
      ],
    );
  }

  String _promoSubtitle(String code) {
    final promotion = _previewForCode(code);
    if (promotion != null) {
      final label = promotion["label"] ?? promotion["name"] ?? "Applied";
      return "$label · −${_price(promotion["discount"])}";
    }
    if (_promoPreviewLoading) return "Updating discount";
    if (_promoPreviewError != null) {
      return "Accepted; the discount will be recalculated when you place the order.";
    }
    return "Not currently applicable to this cart";
  }

  Widget _paymentSection() => Card(
    child: Padding(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            "Payment method",
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              ChoiceChip(
                label: const Text("Cash on delivery"),
                selected: _paymentMethod == "CashOnDelivery",
                onSelected: (_) => setState(() {
                  _paymentMethod = "CashOnDelivery";
                }),
              ),
              if (_onlinePaymentsAvailable)
                ChoiceChip(
                  label: const Text("Mobile money"),
                  selected: _paymentMethod == "MobileMoney",
                  onSelected: (_) => setState(() {
                    _paymentMethod = "MobileMoney";
                  }),
                ),
            ],
          ),
          if (!_onlinePaymentsAvailable) ...[
            const SizedBox(height: 8),
            Text(
              _hasSellerOffers
                  ? "Each store collects payment in cash when its package is delivered."
                  : "Online payment is not configured yet. Pay when your order is delivered.",
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
          if (_paymentMethod == "MobileMoney") ...[
            const SizedBox(height: 8),
            _savedPaymentMethodPicker(),
            TextFormField(
              controller: _mobileMoneyPhone,
              keyboardType: TextInputType.phone,
              onChanged: (_) => _mobileMoneyPhoneChanged(),
              decoration: const InputDecoration(
                labelText: "Mobile money phone number",
                hintText: "699999999",
              ),
              validator: (value) {
                final digits = (value ?? "").replaceAll(RegExp(r"\D"), "");
                return digits.length < 9 || digits.length > 13
                    ? "Enter a valid phone number"
                    : null;
              },
            ),
            const SizedBox(height: 8),
            DropdownButtonFormField<String>(
              key: ValueKey(_mobileMoneyOperator),
              initialValue: _mobileMoneyOperator,
              decoration: const InputDecoration(
                labelText: "Mobile money operator",
              ),
              items: [
                const DropdownMenuItem(
                  value: "",
                  child: Text("Choose a supported operator"),
                ),
                ..._mobileMoneyOperators.map(
                  (operator) => DropdownMenuItem(
                    value: operator["code"],
                    child: Text(operator["label"]!),
                  ),
                ),
              ],
              onChanged: (value) {
                if (value != null) {
                  setState(() {
                    _mobileMoneyOperator = value;
                    _hasEditedPaymentDetails = true;
                  });
                }
              },
            ),
            if (AuthScope.of(context).user != null &&
                _selectedPaymentMethodId == null)
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                value: _savePaymentMethodToProfile,
                title: const Text("Save this number to my profile"),
                subtitle: const Text("Reuse it for future payments"),
                controlAffinity: ListTileControlAffinity.leading,
                onChanged: (value) => setState(
                  () => _savePaymentMethodToProfile = value ?? false,
                ),
              ),
            if (_selectedSavedPaymentMethod != null &&
                _operatorForProvider(
                      (_selectedSavedPaymentMethod!["details"]
                              as Map)["provider"]
                          ?.toString(),
                    ) !=
                    _mobileMoneyOperator)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  "The selected operator doesn't match the saved number's provider. Choose a matching method or enter a different number.",
                  style: Theme.of(context).textTheme.bodySmall
                      ?.copyWith(color: Theme.of(context).colorScheme.error),
                ),
              ),
            const SizedBox(height: 8),
            Text(
              "You’ll confirm the payment with your operator in a secure browser page.",
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ],
      ),
    ),
  );

  Widget _summaryLine(String label, String value, {bool strong = false}) => Row(
    children: [
      Text(
        label,
        style: strong ? const TextStyle(fontWeight: FontWeight.w700) : null,
      ),
      const Spacer(),
      Text(
        value,
        style: strong ? const TextStyle(fontWeight: FontWeight.w700) : null,
      ),
    ],
  );
}

String _cartLineKey(CartLine item) => item.id.isNotEmpty
    ? item.id
    : "${item.productId}:${item.variant ?? ""}:${item.sellerListingId ?? ""}";

_MarketplaceDelivery _buildMarketplaceDelivery(
  List<CartLine> items,
  Map<String, Map<String, dynamic>> productsById,
) {
  final groupData = <String, Map<String, dynamic>>{};
  final legacyItemIds = <String>{};
  final itemPrices = <String, num>{};
  var subtotal = 0.0;
  var listedLineCount = 0;
  var legacyLineCount = 0;
  var unavailableSellerLineCount = 0;

  for (final item in items) {
    final itemKey = _cartLineKey(item);
    final product = productsById[item.productId];
    if (product == null) {
      legacyItemIds.add(itemKey);
      legacyLineCount++;
      itemPrices[itemKey] = item.price;
      subtotal += item.price * item.quantity;
      continue;
    }

    Map<String, dynamic>? variant;
    final rawVariants = product["variants"];
    if (item.variant != null && rawVariants is List) {
      for (final rawVariant in rawVariants.whereType<Map>()) {
        final candidate = Map<String, dynamic>.from(rawVariant);
        final identifiers = [
          candidate["variantId"],
          candidate["_id"],
          candidate["sku"],
          candidate["value"],
        ];
        if (identifiers.whereType<Object>().any(
          (value) => value.toString() == item.variant,
        )) {
          variant = candidate;
          break;
        }
      }
    }

    final rawOffers = variant?['sellerOffers'] ?? product['sellerOffers'];
    final offers = rawOffers is List
        ? rawOffers
              .whereType<Map>()
              .map((offer) => Map<String, dynamic>.from(offer))
              .toList()
        : <Map<String, dynamic>>[];
    final selectedListingId = item.sellerListingId?.trim() ?? "";
    final matchingOffers = offers.where((offer) {
      if (selectedListingId.isEmpty) return true;
      final listingId = (offer["sellerListingId"] ?? offer["_id"] ?? "")
          .toString();
      return listingId == selectedListingId;
    }).toList()..sort((a, b) => _num(a["price"]).compareTo(_num(b["price"])));

    if (selectedListingId.isNotEmpty && matchingOffers.isEmpty) {
      unavailableSellerLineCount++;
      itemPrices[itemKey] = item.price;
      subtotal += item.price * item.quantity;
      continue;
    }

    Map<String, dynamic>? selectedOffer;
    for (final offer in matchingOffers) {
      var available = _num(offer["availableQuantity"]);
      if (!offer.containsKey("availableQuantity")) {
        available = _num(offer["quantity"]) - _num(offer["reserved"]);
      }
      if (available >= item.quantity) {
        selectedOffer = offer;
        break;
      }
    }

    if (matchingOffers.isNotEmpty && selectedOffer == null) {
      unavailableSellerLineCount++;
      final fallback = _num(matchingOffers.first["price"]);
      itemPrices[itemKey] = fallback > 0 ? fallback : item.price;
      subtotal += itemPrices[itemKey]! * item.quantity;
      continue;
    }

    final selected = selectedOffer;
    final sellerId = selected?["sellerId"]?.toString() ?? "";
    if (selected == null || sellerId.isEmpty) {
      legacyItemIds.add(itemKey);
      legacyLineCount++;
      final variantPrice = _num(variant?["price"]);
      final productPrice = _num(product["price"] ?? product["listPrice"]);
      final price = variantPrice > 0
          ? variantPrice
          : productPrice > 0
          ? productPrice
          : item.price;
      itemPrices[itemKey] = price;
      subtotal += price * item.quantity;
      continue;
    }

    listedLineCount++;
    final unitPrice = _num(selected["price"]);
    itemPrices[itemKey] = unitPrice;
    subtotal += unitPrice * item.quantity;
    final group = groupData.putIfAbsent(sellerId, () {
      final regions = selected["deliveryRegions"];
      return {
        "sellerName":
            selected["sellerName"]?.toString().trim().isNotEmpty == true
            ? selected["sellerName"].toString()
            : "Novaorizon store",
        "subtotal": 0.0,
        "deliveryFee": _num(selected["deliveryFee"]),
        "freeDeliveryThreshold": selected["freeDeliveryThreshold"] == null
            ? null
            : _num(selected["freeDeliveryThreshold"]),
        "estimateDays": _num(selected["estimatedDeliveryDays"]) > 0
            ? _num(selected["estimatedDeliveryDays"]).toInt()
            : 3,
        "deliveryRegions": regions is List
            ? regions.map((region) => region.toString()).toList()
            : <String>[],
        "deliveryInstructions":
            selected["deliveryInstructions"]?.toString() ?? "",
      };
    });
    group["subtotal"] = _num(group["subtotal"]) + unitPrice * item.quantity;
  }

  final groups = groupData.entries.map((entry) {
    final group = entry.value;
    final threshold = group["freeDeliveryThreshold"] as num?;
    final groupSubtotal = _num(group["subtotal"]);
    final fee = threshold != null && groupSubtotal >= threshold
        ? 0
        : _num(group["deliveryFee"]);
    return _StoreDelivery(
      sellerId: entry.key,
      sellerName: group["sellerName"].toString(),
      subtotal: groupSubtotal,
      deliveryFee: fee,
      estimateDays: group["estimateDays"] as int,
      deliveryRegions: List<String>.from(group["deliveryRegions"] as List),
      deliveryInstructions: group["deliveryInstructions"].toString(),
    );
  }).toList();

  return _MarketplaceDelivery(
    groups: groups,
    legacyItemIds: legacyItemIds,
    itemPrices: itemPrices,
    subtotal: subtotal,
    listedLineCount: listedLineCount,
    legacyLineCount: legacyLineCount,
    unavailableSellerLineCount: unavailableSellerLineCount,
  );
}

class _MarketplaceDelivery {
  const _MarketplaceDelivery({
    required this.groups,
    required this.legacyItemIds,
    required this.itemPrices,
    required this.subtotal,
    required this.listedLineCount,
    required this.legacyLineCount,
    required this.unavailableSellerLineCount,
  });

  static const empty = _MarketplaceDelivery(
    groups: [],
    legacyItemIds: {},
    itemPrices: {},
    subtotal: 0,
    listedLineCount: 0,
    legacyLineCount: 0,
    unavailableSellerLineCount: 0,
  );

  final List<_StoreDelivery> groups;
  final Set<String> legacyItemIds;
  final Map<String, num> itemPrices;
  final num subtotal;
  final int listedLineCount;
  final int legacyLineCount;
  final int unavailableSellerLineCount;

  num get shippingCost =>
      groups.fold(0, (sum, group) => sum + group.deliveryFee);

  num priceFor(CartLine item) => itemPrices[_cartLineKey(item)] ?? item.price;
}

class _StoreDelivery {
  const _StoreDelivery({
    required this.sellerId,
    required this.sellerName,
    required this.subtotal,
    required this.deliveryFee,
    required this.estimateDays,
    required this.deliveryRegions,
    required this.deliveryInstructions,
  });

  final String sellerId;
  final String sellerName;
  final num subtotal;
  final num deliveryFee;
  final int estimateDays;
  final List<String> deliveryRegions;
  final String deliveryInstructions;
}

num _num(dynamic value) =>
    value is num ? value : num.tryParse(value?.toString() ?? "") ?? 0;

String _price(num value) => "${value.round()} CFA";

const _mobileMoneyOperators = [
  {"code": "CM_ORANGEMONEY", "label": "Orange Money"},
  {"code": "CM_MTNMOBILEMONEY", "label": "MTN Mobile Money"},
  {"code": "CM_EUMM", "label": "Express Union"},
];
