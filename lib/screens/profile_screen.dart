import "dart:typed_data";

import "package:image_picker/image_picker.dart";
import "package:material_ui/material_ui.dart";
import "package:url_launcher/url_launcher.dart";

import "../auth_scope.dart";
import "../config.dart";
import "../i18n/i18n.dart";
import "../services/api_client.dart";
import "../services/app_settings.dart";
import "login_screen.dart";
import "my_orders_screen.dart";
import "order_detail_screen.dart";
import "register_screen.dart";
import "wishlist_screen.dart";

class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key});

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  bool _showRegister = false;
  String? _profileRequestedFor;
  bool _profileLoading = false;
  Map<String, dynamic> _profile = {};
  List<Map<String, dynamic>> _addresses = [];
  List<Map<String, dynamic>> _paymentMethods = [];

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final userId = AuthScope.of(context).user?.id;
    if (userId == null) {
      _profileRequestedFor = null;
      return;
    }
    if (_profileRequestedFor != userId) {
      _profileRequestedFor = userId;
      _profile = {};
      _addresses = [];
      _paymentMethods = [];
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _loadProfile();
      });
    }
  }

  Future<void> _loadProfile({bool showLoading = true}) async {
    final api = AuthScope.of(context).api;
    if (showLoading) setState(() => _profileLoading = true);

    Map<String, dynamic> profile = _profile;
    List<Map<String, dynamic>> addresses = _addresses;
    List<Map<String, dynamic>> paymentMethods = _paymentMethods;
    try {
      final result = await api.get("/api/users/me");
      if (!mounted) return;
      if (result is Map<String, dynamic>) {
        profile = result;
        final rawPreferences = result["preferences"];
        if (rawPreferences is Map) {
          await AppSettingsScope.of(context)
              .applyPreferences(Map<String, dynamic>.from(rawPreferences));
        }
      }
    } catch (_) {}
    try {
      final result = await api.get("/api/addresses");
      addresses = _asMapList(result);
    } catch (_) {}
    try {
      final result = await api.get("/api/payment-methods");
      paymentMethods = _asMapList(result);
    } catch (_) {}

    if (!mounted) return;
    setState(() {
      _profile = profile;
      _addresses = addresses;
      _paymentMethods = paymentMethods;
      _profileLoading = false;
    });
  }

  Future<void> _openWeb(String path) async {
    final base = AppConfig.webBaseUrl.replaceAll(RegExp(r"/+$"), "");
    final uri = Uri.tryParse("$base$path");
    if (uri == null) return;
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  Future<void> _openSellerOnboarding() async {
    final base = AppConfig.adminBaseUrl.replaceAll(RegExp(r"/+$"), "");
    final uri = Uri.tryParse("$base/seller/apply");
    if (uri == null) return;
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  Future<void> _confirmDeleteAccount() async {
    final auth = AuthScope.of(context);
    final passwordController = TextEditingController();
    String? dialogError;
    bool submitting = false;

    final confirmed = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          title: const Text("Delete account?"),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  "This permanently deactivates your Novaorizon account. "
                  "Your profile, addresses, payment methods and wishlist are removed. "
                  "Past orders are retained for accounting only.",
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: passwordController,
                  obscureText: true,
                  autofillHints: const [AutofillHints.password],
                  decoration: const InputDecoration(
                    labelText: "Password",
                    prefixIcon: Icon(Icons.lock_outline),
                  ),
                ),
                if (dialogError != null) ...[
                  const SizedBox(height: 10),
                  Text(
                    dialogError!,
                    style: TextStyle(
                      color: Theme.of(dialogContext).colorScheme.error,
                    ),
                  ),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: submitting
                  ? null
                  : () => Navigator.of(dialogContext).pop(false),
              child: const Text("Cancel"),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: Theme.of(dialogContext).colorScheme.error,
                foregroundColor: Theme.of(dialogContext).colorScheme.onError,
              ),
              onPressed: submitting
                  ? null
                  : () async {
                      if (passwordController.text.isEmpty) {
                        setDialogState(
                          () => dialogError = "Enter your password to confirm.",
                        );
                        return;
                      }
                      setDialogState(() {
                        submitting = true;
                        dialogError = null;
                      });
                      final ok = await auth.deleteAccount(
                        password: passwordController.text,
                      );
                      if (!dialogContext.mounted) return;
                      if (ok) {
                        Navigator.of(dialogContext).pop(true);
                        return;
                      }
                      setDialogState(() {
                        submitting = false;
                        dialogError =
                            auth.error ?? "Could not delete your account.";
                      });
                    },
              child: submitting
                  ? const SizedBox(
                      height: 18,
                      width: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Text("Delete account"),
            ),
          ],
        ),
      ),
    );

    passwordController.dispose();
    if (!mounted || confirmed != true) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text("Your Novaorizon account has been deleted."),
      ),
    );
  }

  Future<String?> _saveProfile(Map<String, dynamic> payload) async {
    try {
      final api = AuthScope.of(context).api;
      final settings = AppSettingsScope.of(context);
      await api.patch("/api/users/me", body: payload);
      if (!mounted) return "Profile screen is no longer active.";
      final preferences = payload["preferences"];
      if (preferences is Map) {
        await settings.applyPreferences(Map<String, dynamic>.from(preferences));
      }
      await _loadProfile(showLoading: false);
      return null;
    } catch (error) {
      return error.toString();
    }
  }

  Future<void> _openEditor(Map<String, dynamic> profile) {
    final auth = AuthScope.of(context);
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => _ProfileEditSheet(
        profile: profile,
        api: auth.api,
        onSave: _saveProfile,
      ),
    );
  }

  Future<void> _openPreferences(Map<String, dynamic> preferences) =>
      showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        builder: (_) => _PreferencesSheet(
          preferences: preferences,
          onSave: (value) => _saveProfile({"preferences": value}),
        ),
      );

  Future<void> _openNotifications(Map<String, dynamic> preferences) =>
      showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        builder: (_) => _NotificationsSheet(
          preferences: preferences,
          onSave: (value) => _saveProfile({"preferences": value}),
        ),
      );

  Future<void> _openChangePassword() => showDialog<void>(
    context: context,
    builder: (_) => const _ChangePasswordDialog(),
  );

  Future<void> _openRecords(String title, String path) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => _ProfileRecordsScreen(title: title, path: path),
      ),
    );
    if (mounted) await _loadProfile(showLoading: false);
  }

  @override
  Widget build(BuildContext context) {
    final auth = AuthScope.of(context);

    if (!auth.initialized) {
      return const Center(child: CircularProgressIndicator());
    }

    if (!auth.isAuthenticated) {
      if (_showRegister) {
        return RegisterScreen(
          onBack: () => setState(() => _showRegister = false),
        );
      }
      return LoginScreen(
        onRegister: () => setState(() => _showRegister = true),
      );
    }

    final user = auth.user!;
    final name = _profile["name"]?.toString().trim().isNotEmpty == true
        ? _profile["name"].toString().trim()
        : user.displayName;
    final email = _profile["email"]?.toString() ?? user.email;
    final image = _profile.containsKey("image")
        ? _profile["image"]?.toString()
        : user.image;
    final phone = _profile["phone"] is Map
        ? _profile["phone"] as Map
        : const <String, dynamic>{};
    final phoneLabel = phone["e164"]?.toString().trim().isNotEmpty == true
        ? phone["e164"].toString()
        : [phone["countryCode"], phone["number"]]
              .where(
                (part) => part != null && part.toString().trim().isNotEmpty,
              )
              .join(" ");
    final preferences = _profile["preferences"] is Map
        ? Map<String, dynamic>.from(_profile["preferences"] as Map)
        : <String, dynamic>{};
    final locale = normalizeLocale(preferences["language"]?.toString());
    final hasName = name.trim().split(RegExp(r"\s+")).length >= 2;
    final hasPhone = phoneLabel.trim().isNotEmpty;
    final hasAvatar = image != null && image.trim().isNotEmpty;
    final hasPreferences = [
      "language",
      "currency",
      "theme",
    ].every((key) => preferences[key]?.toString().trim().isNotEmpty == true);
    final completed = [
      hasName,
      hasPhone,
      hasAvatar,
      hasPreferences,
    ].where((value) => value).length;
    final completion = (completed / 4);
    final missing = <String>[
      if (!hasName) "name",
      if (!hasPhone) "phone number",
      if (!hasAvatar) "profile photo",
      if (!hasPreferences) "preferences",
    ];

    return Scaffold(
      appBar: AppBar(title: const Text("Profile")),
      body: RefreshIndicator(
        onRefresh: () => _loadProfile(),
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 28),
          children: [
            if (!_profileLoading && missing.isNotEmpty)
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(18),
                  gradient: const LinearGradient(
                    colors: [Color(0xFFFFF7E8), Color(0xFFFFF1E8)],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  border: Border.all(color: const Color(0xFFF3D8B0)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                "Complete your profile",
                                style: TextStyle(
                                  color: Color(0xFF8A4B12),
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                "Missing: ${missing.join(", ")}",
                                style: const TextStyle(
                                  color: Color(0xFF8A4B12),
                                  fontSize: 13,
                                ),
                              ),
                            ],
                          ),
                        ),
                        TextButton(
                          onPressed: () => _openEditor({
                            ..._profile,
                            "name": name,
                            "email": email,
                          }),
                          child: const Text("Complete"),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text(
                          "Progress",
                          style: TextStyle(
                            color: Color(0xFF8A4B12),
                            fontSize: 12,
                          ),
                        ),
                        Text(
                          "${(completion * 100).round()}%",
                          style: const TextStyle(
                            color: Color(0xFF8A4B12),
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 5),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(20),
                      child: LinearProgressIndicator(
                        value: completion,
                        minHeight: 7,
                        backgroundColor: const Color(0xFFFFE8C5),
                        color: const Color(0xFFF59E0B),
                      ),
                    ),
                  ],
                ),
              ),
            if (!_profileLoading && missing.isNotEmpty)
              const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(20),
                gradient: const LinearGradient(
                  colors: [Color(0xFFEAF3FF), Color(0xFFF1F0FF)],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                border: Border.all(color: const Color(0xFFDCE7F6)),
                boxShadow: [
                  BoxShadow(
                    color: const Color(0xFF07305E).withValues(alpha: 0.06),
                    blurRadius: 18,
                    offset: const Offset(0, 8),
                  ),
                ],
              ),
              child: Row(
                children: [
                  _ProfileAvatar(name: name, image: image, radius: 30),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.titleMedium
                              ?.copyWith(fontWeight: FontWeight.w800),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          email,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.bodySmall
                              ?.copyWith(
                                color: Theme.of(context)
                                    .colorScheme
                                    .onSurfaceVariant,
                              ),
                        ),
                        if (phoneLabel.isNotEmpty) ...[
                          const SizedBox(height: 3),
                          Text(
                            phoneLabel,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.bodySmall
                                ?.copyWith(
                                  color: Theme.of(context)
                                      .colorScheme
                                      .onSurfaceVariant,
                                ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton.filledTonal(
                    tooltip: "Edit profile",
                    onPressed: () => _openEditor({
                      ..._profile,
                      "name": name,
                      "email": email,
                    }),
                    icon: const Icon(Icons.edit_outlined),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 20),
            _ProfileSectionHeading(tr(locale, "app.section.account")),
            const SizedBox(height: 8),
            _ProfileActionCard(
              children: [
                _ProfileActionRow(
                  icon: Icons.person_outline_rounded,
                  title: tr(locale, "app.editProfile"),
                  subtitle: tr(locale, "app.editProfileHint"),
                  onTap: () =>
                      _openEditor({..._profile, "name": name, "email": email}),
                ),
                _ProfileActionRow(
                  icon: Icons.lock_outline_rounded,
                  title: tr(locale, "profile.changePassword"),
                  subtitle: tr(locale, "profile.changePasswordHint"),
                  onTap: _openChangePassword,
                ),
                _ProfileActionRow(
                  icon: Icons.storefront_outlined,
                  title: tr(locale, "seller.cta"),
                  subtitle: tr(locale, "seller.ctaSubtitle"),
                  onTap: _openSellerOnboarding,
                ),
                _ProfileActionRow(
                  icon: Icons.tune_rounded,
                  title: tr(locale, "app.languageTheme"),
                  subtitle:
                      "${(preferences["language"] ?? "en").toString().toUpperCase()} · ${preferences["currency"] ?? "XAF"} · ${preferences["theme"] ?? "system"}",
                  onTap: () => _openPreferences(preferences),
                ),
                _ProfileActionRow(
                  icon: Icons.notifications_none_rounded,
                  title: tr(locale, "app.notificationsPermissions"),
                  subtitle: tr(locale, "app.notificationsPermissionsHint"),
                  onTap: () => _openNotifications(preferences),
                  isLast: true,
                ),
              ],
            ),
            const SizedBox(height: 18),
            _ProfileSectionHeading(tr(locale, "app.section.shopping")),
            const SizedBox(height: 8),
            _ProfileActionCard(
              children: [
                _ProfileActionRow(
                  icon: Icons.receipt_long_outlined,
                  title: tr(locale, "app.myOrders"),
                  subtitle: tr(locale, "app.myOrdersHint"),
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => MyOrdersScreen(
                        onSignIn: () => Navigator.of(context).pop(),
                      ),
                    ),
                  ),
                ),
                _ProfileActionRow(
                  icon: Icons.location_on_outlined,
                  title: tr(locale, "app.addresses"),
                  subtitle: _addresses.isEmpty
                      ? tr(locale, "app.addressesHint")
                      : "${_addresses.length} saved ${_addresses.length == 1 ? "address" : "addresses"}",
                  onTap: () => _openRecords("My addresses", "/api/addresses"),
                ),
                _ProfileActionRow(
                  icon: Icons.credit_card_outlined,
                  title: tr(locale, "app.paymentMethods"),
                  subtitle: _paymentMethods.isEmpty
                      ? tr(locale, "app.paymentMethodsHint")
                      : "${_paymentMethods.length} saved ${_paymentMethods.length == 1 ? "method" : "methods"}",
                  onTap: () =>
                      _openRecords("Payment methods", "/api/payment-methods"),
                ),
                _ProfileActionRow(
                  icon: Icons.favorite_border_rounded,
                  title: tr(locale, "app.wishlist"),
                  subtitle: tr(locale, "app.wishlistHint"),
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => WishlistScreen(api: auth.api),
                    ),
                  ),
                ),
                _ProfileActionRow(
                  icon: Icons.star_border_rounded,
                  title: tr(locale, "app.myReviews"),
                  subtitle: tr(locale, "app.myReviewsHint"),
                  onTap: () =>
                      _openRecords("My reviews", "/api/reviews/mine?limit=20"),
                  isLast: true,
                ),
              ],
            ),
            const SizedBox(height: 18),
            _ProfileSectionHeading(tr(locale, "app.section.recentOrders")),
            const SizedBox(height: 8),
            _MyOrders(api: auth.api),
            const SizedBox(height: 18),
            _ProfileSectionHeading(tr(locale, "app.section.helpSupport")),
            const SizedBox(height: 8),
            _ProfileActionCard(
              children: [
                _ProfileActionRow(
                  icon: Icons.support_agent_outlined,
                  title: tr(locale, "app.contactSupport"),
                  subtitle: tr(locale, "app.contactSupportHint"),
                  onTap: () => _openWeb("/contact"),
                ),
                _ProfileActionRow(
                  icon: Icons.assignment_return_outlined,
                  title: tr(locale, "app.returnsRefunds"),
                  subtitle: tr(locale, "app.returnsRefundsHint"),
                  onTap: () => _openWeb("/returns-refunds"),
                ),
                _ProfileActionRow(
                  icon: Icons.privacy_tip_outlined,
                  title: tr(locale, "app.privacyPolicy"),
                  subtitle: tr(locale, "app.privacyPolicyHint"),
                  onTap: () => _openWeb("/privacy"),
                ),
                _ProfileActionRow(
                  icon: Icons.gavel_outlined,
                  title: tr(locale, "app.termsOfService"),
                  subtitle: tr(locale, "app.termsOfServiceHint"),
                  onTap: () => _openWeb("/terms"),
                ),
              ],
            ),
            const SizedBox(height: 18),
            _ProfileSectionHeading(tr(locale, "app.section.accountRemoval")),
            const SizedBox(height: 8),
            _ProfileActionCard(
              children: [
                _ProfileActionRow(
                  icon: Icons.delete_forever_outlined,
                  title: tr(locale, "app.deleteAccount"),
                  subtitle: tr(locale, "app.deleteAccountHint"),
                  onTap: _confirmDeleteAccount,
                  danger: true,
                  isLast: true,
                ),
              ],
            ),
            const SizedBox(height: 18),
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                foregroundColor: Theme.of(context).colorScheme.error,
                side: BorderSide(
                  color: Theme.of(context).colorScheme.error
                      .withValues(alpha: .3),
                ),
                padding: const EdgeInsets.symmetric(vertical: 14),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
              onPressed: auth.busy ? null : auth.logout,
              icon: const Icon(Icons.logout_rounded),
              label: Text(tr(locale, "common.signOut")),
            ),
          ],
        ),
      ),
    );
  }
}

class _ProfileSectionHeading extends StatelessWidget {
  const _ProfileSectionHeading(this.title);

  final String title;

  @override
  Widget build(BuildContext context) => Text(
    title,
    style: Theme.of(context).textTheme.titleSmall
        ?.copyWith(fontWeight: FontWeight.w800, letterSpacing: .2),
  );
}

class _ProfileActionCard extends StatelessWidget {
  const _ProfileActionCard({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Card(
    margin: EdgeInsets.zero,
    elevation: 0,
    shape: RoundedRectangleBorder(
      side: BorderSide(color: Theme.of(context).colorScheme.outlineVariant),
      borderRadius: BorderRadius.circular(18),
    ),
    clipBehavior: Clip.antiAlias,
    child: Column(children: children),
  );
}

class _ProfileActionRow extends StatelessWidget {
  const _ProfileActionRow({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.isLast = false,
    this.danger = false,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  final bool isLast;
  final bool danger;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final accent = danger ? theme.colorScheme.error : theme.colorScheme.primary;
    return Column(
      children: [
        InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: accent.withValues(alpha: .09),
                    borderRadius: BorderRadius.circular(13),
                  ),
                  child: Icon(icon, color: accent, size: 21),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          color: danger ? theme.colorScheme.error : null,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 6),
                Icon(
                  Icons.chevron_right_rounded,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ],
            ),
          ),
        ),
        if (!isLast)
          Divider(
            height: 1,
            indent: 66,
            color: theme.colorScheme.outlineVariant,
          ),
      ],
    );
  }
}

class _ProfileAvatar extends StatelessWidget {
  const _ProfileAvatar({
    required this.name,
    required this.image,
    required this.radius,
  });

  final String name;
  final String? image;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final initial = name.trim().isEmpty ? "U" : name.trim()[0].toUpperCase();
    final url = image?.trim() ?? "";
    return Container(
      width: radius * 2,
      height: radius * 2,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: Theme.of(context).colorScheme.primary.withValues(alpha: .12),
        border: Border.all(color: Colors.white, width: 2),
      ),
      clipBehavior: Clip.antiAlias,
      child: url.isEmpty
          ? Center(
              child: Text(
                initial,
                style: TextStyle(
                  fontSize: radius,
                  fontWeight: FontWeight.w800,
                  color: Theme.of(context).colorScheme.primary,
                ),
              ),
            )
          : Image.network(
              url,
              fit: BoxFit.cover,
              errorBuilder: (_, _, _) => Center(
                child: Text(
                  initial,
                  style: TextStyle(
                    fontSize: radius,
                    fontWeight: FontWeight.w800,
                    color: Theme.of(context).colorScheme.primary,
                  ),
                ),
              ),
            ),
    );
  }
}

List<Map<String, dynamic>> _asMapList(dynamic raw) {
  if (raw is List) return raw.whereType<Map<String, dynamic>>().toList();
  if (raw is Map<String, dynamic>) {
    final value = raw["items"] ?? raw["reviews"] ?? raw["data"];
    if (value is List) return value.whereType<Map<String, dynamic>>().toList();
  }
  return [];
}

class _ProfileRecordsScreen extends StatefulWidget {
  const _ProfileRecordsScreen({required this.title, required this.path});

  final String title;
  final String path;

  @override
  State<_ProfileRecordsScreen> createState() => _ProfileRecordsScreenState();
}

class _ProfileRecordsScreenState extends State<_ProfileRecordsScreen> {
  Future<dynamic>? _future;

  bool get _isAddress => widget.title == "My addresses";
  bool get _isPayment => widget.title == "Payment methods";
  bool get _isReview => widget.title == "My reviews";

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _future ??= AuthScope.of(context).api.get(widget.path);
  }

  Future<void> _reload() async {
    final future = AuthScope.of(context).api.get(widget.path);
    setState(() => _future = future);
    try {
      await future;
    } catch (_) {}
  }

  Future<void> _create() async {
    final Map<String, dynamic>? payload = _isAddress
        ? await showDialog<Map<String, dynamic>>(
            context: context,
            builder: (_) => const _AddressEditorDialog(),
          )
        : await showDialog<Map<String, dynamic>>(
            context: context,
            builder: (_) => const _PaymentMethodEditorDialog(),
          );
    if (payload == null || !mounted) return;

    try {
      final api = AuthScope.of(context).api;
      await api.post(
        _isAddress ? "/api/addresses" : "/api/payment-methods",
        body: payload,
      );
      if (!mounted) return;
      await _reload();
      if (mounted) {
        _showMessage(_isAddress ? "Address added" : "Payment method added");
      }
    } catch (error) {
      if (mounted) _showMessage(error.toString());
    }
  }

  Future<void> _editAddress(Map<String, dynamic> address) async {
    final payload = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (_) => _AddressEditorDialog(address: address),
    );
    final id = address["_id"]?.toString();
    if (payload == null || id == null || !mounted) return;
    try {
      await AuthScope.of(context).api
          .patch("/api/addresses/${Uri.encodeComponent(id)}", body: payload);
      if (!mounted) return;
      await _reload();
      if (mounted) _showMessage("Address updated");
    } catch (error) {
      if (mounted) _showMessage(error.toString());
    }
  }

  Future<void> _setDefaultAddress(Map<String, dynamic> address) async {
    final id = address["_id"]?.toString();
    if (id == null) return;
    try {
      await AuthScope.of(context).api
          .patch("/api/addresses/${Uri.encodeComponent(id)}/default");
      if (!mounted) return;
      await _reload();
      if (mounted) _showMessage("Default address updated");
    } catch (error) {
      if (mounted) _showMessage(error.toString());
    }
  }

  Future<void> _setDefaultPaymentMethod(Map<String, dynamic> method) async {
    final id = method["_id"]?.toString();
    if (id == null || id.isEmpty) return;
    try {
      await AuthScope.of(context).api
          .patch("/api/payment-methods/${Uri.encodeComponent(id)}/default");
      if (!mounted) return;
      await _reload();
      if (mounted) _showMessage("Default mobile money method updated");
    } catch (error) {
      if (mounted) _showMessage(error.toString());
    }
  }

  Future<void> _delete(Map<String, dynamic> row) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(_isReview ? "Delete review?" : "Remove saved item?"),
        content: Text(
          _isAddress
              ? "This address will be removed from your account."
              : _isPayment
              ? "This payment method will be removed from your account."
              : "This review will be removed from your profile.",
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text("Cancel"),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text("Remove"),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    final id = row["_id"]?.toString();
    final product = row["productId"];
    final productId = product is Map
        ? product["_id"]?.toString()
        : product?.toString();
    final targetId = _isReview ? productId : id;
    if (targetId == null || targetId.isEmpty) return;

    try {
      final path = _isAddress
          ? "/api/addresses/${Uri.encodeComponent(targetId)}"
          : _isPayment
          ? "/api/payment-methods/${Uri.encodeComponent(targetId)}"
          : "/api/reviews/mine/${Uri.encodeComponent(targetId)}";
      await AuthScope.of(context).api.delete(path);
      if (!mounted) return;
      await _reload();
      if (mounted) _showMessage(_isReview ? "Review removed" : "Item removed");
    } catch (error) {
      if (mounted) _showMessage(error.toString());
    }
  }

  void _showMessage(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message), behavior: SnackBarBehavior.floating),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(widget.title),
      actions: [
        if (_isAddress || _isPayment)
          IconButton(
            tooltip: _isAddress ? "Add address" : "Add payment method",
            onPressed: _create,
            icon: const Icon(Icons.add_rounded),
          ),
      ],
    ),
    body: FutureBuilder<dynamic>(
      future: _future,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const Center(child: CircularProgressIndicator());
        }
        if (snapshot.hasError) {
          return Center(
            child: TextButton.icon(
              onPressed: _reload,
              icon: const Icon(Icons.refresh),
              label: const Text("Could not load. Try again"),
            ),
          );
        }
        final rows = _asMapList(snapshot.data);
        if (rows.isEmpty) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(32),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    widget.title == "My addresses"
                        ? Icons.location_on_outlined
                        : widget.title == "Payment methods"
                        ? Icons.credit_card_outlined
                        : Icons.star_border_rounded,
                    size: 44,
                    color: Theme.of(context).colorScheme.primary,
                  ),
                  const SizedBox(height: 12),
                  Text("No ${widget.title.toLowerCase()} yet."),
                  if (_isAddress || _isPayment) ...[
                    const SizedBox(height: 12),
                    FilledButton.icon(
                      onPressed: _create,
                      icon: const Icon(Icons.add),
                      label: Text(_isAddress ? "Add address" : "Add method"),
                    ),
                  ],
                ],
              ),
            ),
          );
        }
        return ListView.separated(
          padding: const EdgeInsets.all(16),
          itemCount: rows.length,
          separatorBuilder: (_, _) => const SizedBox(height: 8),
          itemBuilder: (context, index) => _recordCard(context, rows[index]),
        );
      },
    ),
  );

  Widget _recordCard(BuildContext context, Map<String, dynamic> row) {
    final isAddress = widget.title == "My addresses";
    final isPayment = widget.title == "Payment methods";
    final product = row["productId"] is Map
        ? row["productId"] as Map
        : const <String, dynamic>{};
    final details = row["details"] is Map
        ? row["details"] as Map
        : const <String, dynamic>{};
    final methodType = row["methodType"]?.toString();
    final provider = details["provider"]?.toString();
    final isDefaultPayment =
        isPayment && methodType == "MobileMoney" && row["isDefault"] == true;
    final title = isAddress
        ? row["label"]?.toString() ?? "Address"
        : isPayment
        ? methodType == "MobileMoney"
              ? "${provider ?? "Mobile Money"} Mobile Money"
              : methodType ?? "Payment method"
        : product["name"]?.toString() ?? "Product review";
    final subtitle = isAddress
        ? [
                row["street"],
                [row["city"], row["state"], row["postalCode"]]
                    .where((part) => part != null && part.toString().isNotEmpty)
                    .join(", "),
                row["country"],
              ]
              .where((part) => part != null && part.toString().isNotEmpty)
              .join(", ")
        : isPayment
        ? [details["phoneNumber"], details["email"]]
              .where((part) => part != null && part.toString().isNotEmpty)
              .join(" · ")
        : row["reviewText"]?.toString() ?? row["comment"]?.toString() ?? "";
    final icon = isAddress
        ? Icons.location_on_outlined
        : isPayment
        ? Icons.credit_card_outlined
        : Icons.star_rounded;
    return Card(
      margin: EdgeInsets.zero,
      child: ListTile(
        leading: CircleAvatar(child: Icon(icon)),
        title: Row(
          children: [
            Expanded(
              child: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
            ),
            if ((isAddress && row["isDefault"] == true) ||
                isDefaultPayment) ...[
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.primaryContainer,
                  borderRadius: BorderRadius.circular(30),
                ),
                child: Text(
                  "Default",
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.onPrimaryContainer,
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ],
        ),
        subtitle: Text(subtitle, maxLines: 3, overflow: TextOverflow.ellipsis),
        trailing: isAddress
            ? PopupMenuButton<String>(
                onSelected: (action) {
                  if (action == "edit") _editAddress(row);
                  if (action == "default") _setDefaultAddress(row);
                  if (action == "delete") _delete(row);
                },
                itemBuilder: (context) => [
                  const PopupMenuItem(value: "edit", child: Text("Edit")),
                  if (row["isDefault"] != true)
                    const PopupMenuItem(
                      value: "default",
                      child: Text("Set as default"),
                    ),
                  const PopupMenuItem(value: "delete", child: Text("Delete")),
                ],
              )
            : isPayment && methodType == "MobileMoney"
            ? PopupMenuButton<String>(
                onSelected: (action) {
                  if (action == "default") _setDefaultPaymentMethod(row);
                  if (action == "delete") _delete(row);
                },
                itemBuilder: (context) => [
                  if (row["isDefault"] != true)
                    const PopupMenuItem(
                      value: "default",
                      child: Text("Set as default"),
                    ),
                  const PopupMenuItem(
                    value: "delete",
                    child: Text("Remove payment method"),
                  ),
                ],
              )
            : isPayment || _isReview
            ? IconButton(
                tooltip: _isReview ? "Delete review" : "Remove payment method",
                onPressed: () => _delete(row),
                icon: Icon(
                  Icons.delete_outline_rounded,
                  color: Theme.of(context).colorScheme.error,
                ),
              )
            : null,
      ),
    );
  }
}

class _AddressEditorDialog extends StatefulWidget {
  const _AddressEditorDialog({this.address});

  final Map<String, dynamic>? address;

  @override
  State<_AddressEditorDialog> createState() => _AddressEditorDialogState();
}

class _AddressEditorDialogState extends State<_AddressEditorDialog> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _label;
  late final TextEditingController _street;
  late final TextEditingController _city;
  late final TextEditingController _state;
  late final TextEditingController _postalCode;
  late final TextEditingController _country;
  late bool _isDefault;

  @override
  void initState() {
    super.initState();
    final address = widget.address ?? const <String, dynamic>{};
    _label = TextEditingController(text: address["label"]?.toString());
    _street = TextEditingController(text: address["street"]?.toString());
    _city = TextEditingController(text: address["city"]?.toString());
    _state = TextEditingController(text: address["state"]?.toString());
    _postalCode = TextEditingController(
      text: address["postalCode"]?.toString(),
    );
    _country = TextEditingController(
      text: address["country"]?.toString() ?? "Cameroon",
    );
    _isDefault = address["isDefault"] == true;
  }

  @override
  void dispose() {
    _label.dispose();
    _street.dispose();
    _city.dispose();
    _state.dispose();
    _postalCode.dispose();
    _country.dispose();
    super.dispose();
  }

  String? _required(String? value) =>
      value == null || value.trim().isEmpty ? "Required" : null;

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.address == null ? "Add address" : "Edit address"),
    content: SizedBox(
      width: 440,
      child: Form(
        key: _formKey,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextFormField(
                controller: _label,
                textCapitalization: TextCapitalization.words,
                decoration: const InputDecoration(labelText: "Label"),
                validator: _required,
              ),
              const SizedBox(height: 10),
              TextFormField(
                controller: _street,
                textCapitalization: TextCapitalization.words,
                decoration: const InputDecoration(labelText: "Street"),
                validator: _required,
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: TextFormField(
                      controller: _city,
                      textCapitalization: TextCapitalization.words,
                      decoration: const InputDecoration(labelText: "City"),
                      validator: _required,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextFormField(
                      controller: _state,
                      decoration: const InputDecoration(labelText: "State"),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: TextFormField(
                      controller: _postalCode,
                      decoration: const InputDecoration(
                        labelText: "Postal code",
                      ),
                      validator: _required,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextFormField(
                      controller: _country,
                      textCapitalization: TextCapitalization.words,
                      decoration: const InputDecoration(labelText: "Country"),
                      validator: _required,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              SwitchListTile.adaptive(
                contentPadding: EdgeInsets.zero,
                title: const Text("Set as default address"),
                value: _isDefault,
                onChanged: (value) => setState(() => _isDefault = value),
              ),
            ],
          ),
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text("Cancel"),
      ),
      FilledButton(
        onPressed: () {
          if (!_formKey.currentState!.validate()) return;
          Navigator.pop(context, {
            "label": _label.text.trim(),
            "street": _street.text.trim(),
            "city": _city.text.trim(),
            "state": _state.text.trim(),
            "postalCode": _postalCode.text.trim(),
            "country": _country.text.trim(),
            "isDefault": _isDefault,
          });
        },
        child: Text(widget.address == null ? "Add address" : "Save changes"),
      ),
    ],
  );
}

class _PaymentMethodEditorDialog extends StatefulWidget {
  const _PaymentMethodEditorDialog();

  @override
  State<_PaymentMethodEditorDialog> createState() =>
      _PaymentMethodEditorDialogState();
}

class _PaymentMethodEditorDialogState
    extends State<_PaymentMethodEditorDialog> {
  final _formKey = GlobalKey<FormState>();
  final _phone = TextEditingController();
  final _email = TextEditingController();
  final _reference = TextEditingController();
  String _method = "MobileMoney";
  String _provider = "MTN";

  @override
  void dispose() {
    _phone.dispose();
    _email.dispose();
    _reference.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text("Add payment method"),
    content: SizedBox(
      width: 440,
      child: Form(
        key: _formKey,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DropdownButtonFormField<String>(
                initialValue: _method,
                decoration: const InputDecoration(labelText: "Method"),
                items: const [
                  DropdownMenuItem(
                    value: "MobileMoney",
                    child: Text("Mobile Money"),
                  ),
                  DropdownMenuItem(value: "PayPal", child: Text("PayPal")),
                ],
                onChanged: (value) =>
                    setState(() => _method = value ?? "MobileMoney"),
              ),
              const SizedBox(height: 12),
              if (_method == "MobileMoney") ...[
                TextFormField(
                  controller: _phone,
                  keyboardType: TextInputType.phone,
                  decoration: const InputDecoration(
                    labelText: "Phone number",
                    hintText: "699999999",
                  ),
                  validator: (value) {
                    final digits = (value ?? "").replaceAll(RegExp(r"\D"), "");
                    return digits.length < 9 || digits.length > 13
                        ? "Enter a valid phone number"
                        : null;
                  },
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  initialValue: _provider,
                  decoration: const InputDecoration(
                    labelText: "Mobile operator",
                  ),
                  items: const [
                    DropdownMenuItem(value: "MTN", child: Text("MTN")),
                    DropdownMenuItem(value: "Orange", child: Text("Orange")),
                    DropdownMenuItem(
                      value: "Express Union",
                      child: Text("Express Union"),
                    ),
                    DropdownMenuItem(value: "Camtel", child: Text("Camtel")),
                  ],
                  onChanged: (value) =>
                      setState(() => _provider = value ?? "MTN"),
                ),
                const SizedBox(height: 10),
                TextFormField(
                  controller: _reference,
                  decoration: const InputDecoration(
                    labelText: "Reference (optional)",
                  ),
                ),
              ] else
                TextFormField(
                  controller: _email,
                  keyboardType: TextInputType.emailAddress,
                  decoration: const InputDecoration(labelText: "PayPal email"),
                  validator: (value) {
                    final email = value?.trim() ?? "";
                    return RegExp(r"^[^@\s]+@[^@\s]+\.[^@\s]+$").hasMatch(email)
                        ? null
                        : "Enter a valid email address";
                  },
                ),
              const SizedBox(height: 8),
              Text(
                "Card payments are not enabled yet.",
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text("Cancel"),
      ),
      FilledButton(
        onPressed: () {
          if (!_formKey.currentState!.validate()) return;
          final details = _method == "MobileMoney"
              ? <String, dynamic>{
                  "phoneNumber": _phone.text.replaceAll(RegExp(r"\D"), ""),
                  "provider": _provider,
                  if (_reference.text.trim().isNotEmpty)
                    "reference": _reference.text.trim(),
                }
              : <String, dynamic>{"email": _email.text.trim()};
          Navigator.pop(context, {"methodType": _method, "details": details});
        },
        child: const Text("Add method"),
      ),
    ],
  );
}

typedef _ProfileSave = Future<String?> Function(Map<String, dynamic> payload);

class _ProfileEditSheet extends StatefulWidget {
  const _ProfileEditSheet({
    required this.profile,
    required this.api,
    required this.onSave,
  });

  final Map<String, dynamic> profile;
  final ApiClient api;
  final _ProfileSave onSave;

  @override
  State<_ProfileEditSheet> createState() => _ProfileEditSheetState();
}

class _ProfileEditSheetState extends State<_ProfileEditSheet> {
  late final TextEditingController _name;
  late final TextEditingController _image;
  late final TextEditingController _countryCode;
  late final TextEditingController _phone;
  Uint8List? _imagePreview;
  bool _uploadingImage = false;
  bool _saving = false;
  String? _error;
  DateTime? _dateOfBirth;
  String? _gender;

  @override
  void initState() {
    super.initState();
    final phone = widget.profile["phone"] is Map
        ? widget.profile["phone"] as Map
        : const <String, dynamic>{};
    _name = TextEditingController(text: widget.profile["name"]?.toString());
    _image = TextEditingController(text: widget.profile["image"]?.toString());
    _countryCode = TextEditingController(
      text: phone["countryCode"]?.toString() ?? "+237",
    );
    _phone = TextEditingController(text: phone["number"]?.toString());
    final rawBirthday = widget.profile["dateOfBirth"];
    _dateOfBirth = rawBirthday is DateTime
        ? rawBirthday
        : DateTime.tryParse(rawBirthday?.toString() ?? "");
    final rawGender = widget.profile["gender"]?.toString();
    _gender = const ["male", "female", "other", "prefer_not_to_say"].contains(
      rawGender,
    )
        ? rawGender
        : null;
  }

  @override
  void dispose() {
    _name.dispose();
    _image.dispose();
    _countryCode.dispose();
    _phone.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final name = _name.text.trim();
    if (name.split(RegExp(r"\s+")).length < 2) {
      setState(() => _error = "Please enter both your first and last name.");
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    final error = await widget.onSave({
      "name": name,
      "image": _image.text.trim().isEmpty ? null : _image.text.trim(),
      "phone": {
        "countryCode": _countryCode.text.trim().isEmpty
            ? null
            : _countryCode.text.trim(),
        "number": _phone.text.trim().isEmpty ? null : _phone.text.trim(),
      },
      "dateOfBirth": _dateOfBirth?.toIso8601String(),
      "gender": _gender,
    });
    if (!mounted) return;
    if (error != null) {
      setState(() {
        _saving = false;
        _error = error;
      });
      return;
    }
    Navigator.of(context).pop();
  }

  Future<void> _pickAvatar() async {
    setState(() => _error = null);
    try {
      final picked = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        imageQuality: 82,
        maxWidth: 1600,
        maxHeight: 1600,
      );
      if (picked == null || !mounted) return;

      final bytes = await picked.readAsBytes();
      if (!mounted) return;
      if (bytes.length > 2 * 1024 * 1024) {
        setState(() => _error = "Choose a photo smaller than 2 MB.");
        return;
      }

      final extension = picked.name.split(".").last.toLowerCase();
      var mimeType = picked.mimeType?.toLowerCase();
      if (mimeType == null ||
          mimeType.isEmpty ||
          mimeType == "application/octet-stream") {
        mimeType = switch (extension) {
          "jpg" || "jpeg" => "image/jpeg",
          "png" => "image/png",
          "webp" => "image/webp",
          _ => null,
        };
      }
      if (mimeType == "image/jpg") mimeType = "image/jpeg";
      if (!["image/jpeg", "image/png", "image/webp"].contains(mimeType)) {
        setState(() => _error = "Choose a JPEG, PNG, or WebP photo.");
        return;
      }

      setState(() {
        _uploadingImage = true;
        _imagePreview = bytes;
      });
      final result = await widget.api.uploadMultipart(
        "/api/upload/avatar",
        bytes: bytes,
        filename: picked.name,
        mimeType: mimeType!,
      );
      final url = result is Map ? result["url"]?.toString() : null;
      if (url == null || url.isEmpty) {
        throw const ApiException("The upload did not return a photo URL.");
      }
      if (!mounted) return;
      setState(() {
        _image.text = url;
        _uploadingImage = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _uploadingImage = false;
        _imagePreview = null;
        _error = error.toString();
      });
    }
  }

  Widget _photoPreview(BuildContext context) {
    final url = _image.text.trim();
    final fallback = CircleAvatar(
      radius: 36,
      backgroundColor: Theme.of(context).colorScheme.primaryContainer,
      child: Icon(
        Icons.person_outline_rounded,
        size: 36,
        color: Theme.of(context).colorScheme.primary,
      ),
    );
    final Widget photo;
    if (_imagePreview != null) {
      photo = Image.memory(
        _imagePreview!,
        width: 72,
        height: 72,
        fit: BoxFit.cover,
        errorBuilder: (_, _, _) => fallback,
      );
    } else if (url.isNotEmpty) {
      photo = Image.network(
        url,
        width: 72,
        height: 72,
        fit: BoxFit.cover,
        errorBuilder: (_, _, _) => fallback,
      );
    } else {
      photo = fallback;
    }
    return ClipOval(child: SizedBox(width: 72, height: 72, child: photo));
  }

  @override
  Widget build(BuildContext context) => _ProfileSheetFrame(
    title: "Edit profile",
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        TextField(
          controller: _name,
          textCapitalization: TextCapitalization.words,
          decoration: const InputDecoration(
            labelText: "Full name",
            prefixIcon: Icon(Icons.person_outline),
          ),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            _photoPreview(context),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  OutlinedButton.icon(
                    onPressed: _uploadingImage || _saving ? null : _pickAvatar,
                    icon: _uploadingImage
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.photo_library_outlined),
                    label: Text(
                      _uploadingImage ? "Uploading…" : "Choose photo",
                    ),
                  ),
                  const Text(
                    "JPEG, PNG or WebP · max 2 MB",
                    style: TextStyle(fontSize: 11),
                  ),
                  if (_image.text.isNotEmpty)
                    TextButton.icon(
                      onPressed: _uploadingImage || _saving
                          ? null
                          : () => setState(() {
                              _image.clear();
                              _imagePreview = null;
                            }),
                      icon: const Icon(Icons.delete_outline, size: 17),
                      label: const Text("Remove photo"),
                    ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            SizedBox(
              width: 94,
              child: TextField(
                controller: _countryCode,
                keyboardType: TextInputType.phone,
                decoration: const InputDecoration(labelText: "Code"),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: TextField(
                controller: _phone,
                keyboardType: TextInputType.phone,
                decoration: const InputDecoration(
                  labelText: "Phone number",
                  prefixIcon: Icon(Icons.phone_outlined),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: _saving
                    ? null
                    : () async {
                        final now = DateTime.now();
                        final picked = await showDatePicker(
                          context: context,
                          initialDate: _dateOfBirth ?? DateTime(now.year - 20),
                          firstDate: DateTime(1900),
                          lastDate: now,
                        );
                        if (picked != null) {
                          setState(() => _dateOfBirth = picked);
                        }
                      },
                icon: const Icon(Icons.cake_outlined, size: 18),
                label: Text(
                  _dateOfBirth == null
                      ? "Date of birth"
                      : "${_dateOfBirth!.day.toString().padLeft(2, "0")}/"
                            "${_dateOfBirth!.month.toString().padLeft(2, "0")}/"
                            "${_dateOfBirth!.year}",
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: DropdownButtonFormField<String>(
                initialValue: _gender,
                decoration: const InputDecoration(labelText: "Gender"),
                items: const [
                  DropdownMenuItem(value: "male", child: Text("Male")),
                  DropdownMenuItem(value: "female", child: Text("Female")),
                  DropdownMenuItem(value: "other", child: Text("Other")),
                  DropdownMenuItem(
                    value: "prefer_not_to_say",
                    child: Text("Prefer not to say"),
                  ),
                ],
                onChanged: _saving
                    ? null
                    : (value) => setState(() => _gender = value),
              ),
            ),
          ],
        ),
        if (_error != null) ...[
          const SizedBox(height: 12),
          _ProfileError(_error!),
        ],
        const SizedBox(height: 18),
        _ProfileSaveButton(
          label: "Save profile",
          saving: _saving || _uploadingImage,
          onPressed: _submit,
        ),
      ],
    ),
  );
}

class _PreferencesSheet extends StatefulWidget {
  const _PreferencesSheet({required this.preferences, required this.onSave});

  final Map<String, dynamic> preferences;
  final _ProfileSave onSave;

  @override
  State<_PreferencesSheet> createState() => _PreferencesSheetState();
}

class _PreferencesSheetState extends State<_PreferencesSheet> {
  static const _languages = <String, String>{
    "en": "English",
    "fr": "Français",
  };
  static const _currencies = ["XAF", "USD", "EUR", "GBP", "NGN", "GHS", "KES"];
  static const _themes = ["light", "dark", "system"];
  late String _language;
  late String _currency;
  late String _theme;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final language = widget.preferences["language"]?.toString() ?? "en";
    final currency = widget.preferences["currency"]?.toString() ?? "XAF";
    final theme = widget.preferences["theme"]?.toString() ?? "system";
    _language = _languages.containsKey(language) ? language : "en";
    _currency = _currencies.contains(currency) ? currency : "XAF";
    _theme = _themes.contains(theme) ? theme : "system";
  }

  Future<void> _submit() async {
    setState(() {
      _saving = true;
      _error = null;
    });
    final error = await widget.onSave({
      "language": _language,
      "currency": _currency,
      "theme": _theme,
    });
    if (!mounted) return;
    if (error != null) {
      setState(() {
        _saving = false;
        _error = error;
      });
      return;
    }
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) => _ProfileSheetFrame(
    title: tr(normalizeLocale(_language), "app.languageTheme"),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        DropdownButtonFormField<String>(
          initialValue: _language,
          decoration: InputDecoration(
            labelText: tr(normalizeLocale(_language), "profile.language"),
          ),
          items: _languages.entries
              .map(
                (entry) => DropdownMenuItem(
                  value: entry.key,
                  child: Text(entry.value),
                ),
              )
              .toList(),
          onChanged: _saving
              ? null
              : (value) => setState(() => _language = value ?? "en"),
        ),
        const SizedBox(height: 12),
        DropdownButtonFormField<String>(
          initialValue: _currency,
          decoration: const InputDecoration(labelText: "Currency"),
          items: _currencies
              .map(
                (value) => DropdownMenuItem(value: value, child: Text(value)),
              )
              .toList(),
          onChanged: _saving
              ? null
              : (value) => setState(() => _currency = value ?? "XAF"),
        ),
        const SizedBox(height: 12),
        DropdownButtonFormField<String>(
          initialValue: _theme,
          decoration: const InputDecoration(labelText: "Theme"),
          items: _themes
              .map(
                (value) => DropdownMenuItem(
                  value: value,
                  child: Text(value[0].toUpperCase() + value.substring(1)),
                ),
              )
              .toList(),
          onChanged: _saving
              ? null
              : (value) => setState(() => _theme = value ?? "system"),
        ),
        if (_error != null) ...[
          const SizedBox(height: 12),
          _ProfileError(_error!),
        ],
        const SizedBox(height: 18),
        _ProfileSaveButton(
          label: "Save preferences",
          saving: _saving,
          onPressed: _submit,
        ),
      ],
    ),
  );
}

class _NotificationsSheet extends StatefulWidget {
  const _NotificationsSheet({required this.preferences, required this.onSave});

  final Map<String, dynamic> preferences;
  final _ProfileSave onSave;

  @override
  State<_NotificationsSheet> createState() => _NotificationsSheetState();
}

class _NotificationsSheetState extends State<_NotificationsSheet> {
  late Map<String, bool> _notifications;
  late Map<String, bool> _marketing;
  late bool _priceDropAlerts;
  late bool _backInStockAlerts;
  bool _saving = false;
  String? _error;

  Map<String, bool> _readFlags(String key, Map<String, bool> defaults) {
    final source = widget.preferences[key] is Map
        ? widget.preferences[key] as Map
        : const <dynamic, dynamic>{};
    return defaults.map(
      (name, fallback) => MapEntry(
        name,
        source[name] is bool ? source[name] as bool : fallback,
      ),
    );
  }

  @override
  void initState() {
    super.initState();
    _notifications = _readFlags("notifications", {
      "email": true,
      "push": true,
      "sms": false,
      "whatsapp": false,
    });
    _marketing = _readFlags("marketing", {
      "email": false,
      "push": false,
      "sms": false,
      "whatsapp": false,
      "productRecommendations": false,
    });
    _priceDropAlerts = widget.preferences["priceDropAlerts"] == true;
    _backInStockAlerts = widget.preferences["backInStockAlerts"] == true;
  }

  Future<void> _submit() async {
    setState(() {
      _saving = true;
      _error = null;
    });
    final error = await widget.onSave({
      "notifications": _notifications,
      "marketing": _marketing,
      "priceDropAlerts": _priceDropAlerts,
      "backInStockAlerts": _backInStockAlerts,
    });
    if (!mounted) return;
    if (error != null) {
      setState(() {
        _saving = false;
        _error = error;
      });
      return;
    }
    Navigator.of(context).pop();
  }

  Widget _toggleGroup(
    String title,
    Map<String, bool> values,
    String description,
  ) {
    final labels = <String, String>{
      "email": "Email",
      "push": "Push notifications",
      "sms": "SMS",
      "whatsapp": "WhatsApp",
      "productRecommendations": "Product recommendations",
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: const TextStyle(fontWeight: FontWeight.w800)),
        const SizedBox(height: 3),
        Text(
          description,
          style: Theme.of(context).textTheme.bodySmall
              ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
        ),
        const SizedBox(height: 6),
        for (final entry in values.entries)
          SwitchListTile.adaptive(
            contentPadding: EdgeInsets.zero,
            dense: true,
            title: Text(labels[entry.key] ?? entry.key),
            value: entry.value,
            onChanged: _saving
                ? null
                : (value) => setState(() => values[entry.key] = value),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => _ProfileSheetFrame(
    title: "Notifications & permissions",
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _toggleGroup(
          "Order & account updates",
          _notifications,
          "Important messages about your account and orders.",
        ),
        const Divider(height: 24),
        _toggleGroup(
          "Marketing",
          _marketing,
          "Promotions, offers and product recommendations.",
        ),
        const Divider(height: 24),
        SwitchListTile.adaptive(
          contentPadding: EdgeInsets.zero,
          title: const Text("Price drop alerts"),
          value: _priceDropAlerts,
          onChanged: _saving
              ? null
              : (value) => setState(() => _priceDropAlerts = value),
        ),
        SwitchListTile.adaptive(
          contentPadding: EdgeInsets.zero,
          title: const Text("Back-in-stock alerts"),
          value: _backInStockAlerts,
          onChanged: _saving
              ? null
              : (value) => setState(() => _backInStockAlerts = value),
        ),
        if (_error != null) ...[
          const SizedBox(height: 8),
          _ProfileError(_error!),
        ],
        const SizedBox(height: 12),
        _ProfileSaveButton(
          label: "Save notification settings",
          saving: _saving,
          onPressed: _submit,
        ),
      ],
    ),
  );
}

class _ProfileSheetFrame extends StatelessWidget {
  const _ProfileSheetFrame({required this.title, required this.child});

  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.only(
      left: 20,
      right: 20,
      top: 12,
      bottom: MediaQuery.viewInsetsOf(context).bottom + 20,
    ),
    child: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Center(
            child: Container(
              width: 38,
              height: 4,
              margin: const EdgeInsets.only(bottom: 16),
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.outlineVariant,
                borderRadius: BorderRadius.circular(8),
              ),
            ),
          ),
          Text(
            title,
            style: Theme.of(context).textTheme.titleLarge
                ?.copyWith(fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 18),
          child,
        ],
      ),
    ),
  );
}

class _ProfileError extends StatelessWidget {
  const _ProfileError(this.message);

  final String message;

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    padding: const EdgeInsets.all(10),
    decoration: BoxDecoration(
      color: Theme.of(context).colorScheme.errorContainer,
      borderRadius: BorderRadius.circular(10),
    ),
    child: Text(
      message,
      style: TextStyle(color: Theme.of(context).colorScheme.onErrorContainer),
    ),
  );
}

class _ProfileSaveButton extends StatelessWidget {
  const _ProfileSaveButton({
    required this.label,
    required this.saving,
    required this.onPressed,
  });

  final String label;
  final bool saving;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => FilledButton(
    onPressed: saving ? null : onPressed,
    style: FilledButton.styleFrom(
      padding: const EdgeInsets.symmetric(vertical: 14),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(13)),
    ),
    child: saving
        ? const SizedBox(
            width: 18,
            height: 18,
            child: CircularProgressIndicator(strokeWidth: 2),
          )
        : Text(label),
  );
}

class _MyOrders extends StatefulWidget {
  const _MyOrders({required this.api});

  final dynamic api;

  @override
  State<_MyOrders> createState() => _MyOrdersState();
}

class _MyOrdersState extends State<_MyOrders> {
  late Future<dynamic> _future;

  @override
  void initState() {
    super.initState();
    _future = widget.api.get("/api/checkout/orders?limit=10");
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<dynamic>(
      future: _future,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const Card(
            child: ListTile(
              leading: Icon(Icons.receipt_long_outlined),
              title: Text("Orders"),
              subtitle: Text("Loading…"),
            ),
          );
        }

        final data = snapshot.data;
        final orders = data is Map<String, dynamic> && data["orders"] is List
            ? (data["orders"] as List)
                  .whereType<Map<String, dynamic>>()
                  .toList()
            : <Map<String, dynamic>>[];

        return Card(
          child: Column(
            children: [
              const ListTile(
                leading: Icon(Icons.receipt_long_outlined),
                title: Text("My orders"),
              ),
              if (orders.isEmpty)
                const ListTile(
                  title: Text("No orders yet."),
                  subtitle: Text("Your Novaorizon orders will appear here."),
                )
              else
                for (final order in orders)
                  ListTile(
                    dense: true,
                    title: Text(order["orderNumber"]?.toString() ?? "Order"),
                    subtitle: Text(
                      "${order["orderStatus"] ?? ""} · ${_format(order["total"])}",
                    ),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () {
                      final number = order["orderNumber"]?.toString();
                      if (number == null || number.isEmpty) return;
                      Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => OrderDetailScreen(
                            orderNumber: number,
                            api: widget.api,
                          ),
                        ),
                      );
                    },
                  ),
            ],
          ),
        );
      },
    );
  }
}

String _format(dynamic value) {
  final amount = value is num
      ? value
      : num.tryParse(value?.toString() ?? "") ?? 0;
  return "${amount.round()} F";
}

class _ChangePasswordDialog extends StatefulWidget {
  const _ChangePasswordDialog();

  @override
  State<_ChangePasswordDialog> createState() => _ChangePasswordDialogState();
}

class _ChangePasswordDialogState extends State<_ChangePasswordDialog> {
  final _current = TextEditingController();
  final _next = TextEditingController();
  final _confirm = TextEditingController();
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _current.dispose();
    _next.dispose();
    _confirm.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final current = _current.text;
    final next = _next.text;
    if (current.isEmpty) {
      setState(() => _error = "Enter your current password.");
      return;
    }
    if (next.length < 8) {
      setState(() => _error = "The new password must be at least 8 characters.");
      return;
    }
    if (next != _confirm.text) {
      setState(() => _error = "The new passwords do not match.");
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await AuthScope.of(context).api.post(
        "/api/auth/change-password",
        body: {"currentPassword": current, "newPassword": next},
      );
      if (!mounted) return;
      Navigator.of(context).pop();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text("Password updated.")),
      );
    } on ApiException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } catch (_) {
      if (mounted) setState(() => _error = "Could not change the password.");
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text("Change password"),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: _current,
              obscureText: true,
              autofillHints: const [AutofillHints.password],
              decoration: const InputDecoration(labelText: "Current password"),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _next,
              obscureText: true,
              autofillHints: const [AutofillHints.newPassword],
              decoration: const InputDecoration(labelText: "New password"),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _confirm,
              obscureText: true,
              decoration: const InputDecoration(
                labelText: "Confirm new password",
              ),
            ),
            if (_error != null) ...[
              const SizedBox(height: 12),
              Text(
                _error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.of(context).pop(),
          child: const Text("Cancel"),
        ),
        FilledButton(
          onPressed: _saving ? null : _submit,
          child: _saving
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Text("Update"),
        ),
      ],
    );
  }
}
