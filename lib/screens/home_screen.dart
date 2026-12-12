import "dart:async";
import "dart:math" as math;

import "package:flutter/services.dart";
import "package:material_ui/material_ui.dart";

import "../auth_scope.dart";
import "../services/api_client.dart";
import "../services/notification_realtime_service.dart";
import "../navigation/content_navigator.dart";
import "../widgets/storefront_content.dart";
import "notifications_screen.dart";
import "product_detail_screen.dart";

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key, this.onOpenProfile, this.onOpenSearch});
  final VoidCallback? onOpenProfile;
  final VoidCallback? onOpenSearch;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with WidgetsBindingObserver {
  final ApiClient _api = ApiClient();
  final PageController _pages = PageController();
  final NotificationRealtimeService _notificationRealtime =
      NotificationRealtimeService();
  Timer? _notificationTimer;
  String? _notificationUserId;
  int _unreadNotifications = 0;
  bool _loading = true;
  String? _error;
  List<Map<String, dynamic>> _heroes = [];
  List<Map<String, dynamic>> _tiles = [];
  List<Map<String, dynamic>> _blocks = [];
  List<Map<String, dynamic>> _badges = [];
  final Map<String, List<Map<String, dynamic>>> _tabContent = {};
  final Set<String> _loadingTabContent = {};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _load();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _notificationUserId != null) {
      unawaited(_refreshUnreadNotifications(AuthScope.of(context).api));
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final auth = AuthScope.of(context);
    final userId = auth.user?.id;
    if (userId == _notificationUserId) return;

    _notificationUserId = userId;
    _notificationTimer?.cancel();
    if (userId == null) {
      unawaited(_notificationRealtime.disconnect());
      setState(() => _unreadNotifications = 0);
      return;
    }

    setState(() => _unreadNotifications = 0);
    unawaited(_refreshUnreadNotifications(auth.api));
    unawaited(_connectNotificationRealtime(auth.api, userId));
    _notificationTimer = Timer.periodic(
      const Duration(minutes: 1),
      (_) => _refreshUnreadNotifications(auth.api),
    );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _notificationTimer?.cancel();
    unawaited(_notificationRealtime.disconnect());
    _pages.dispose();
    super.dispose();
  }

  Future<void> _refreshUnreadNotifications(ApiClient api) async {
    try {
      final result = await api.get("/api/notifications?limit=1&unread=true");
      if (!mounted || _notificationUserId == null || result is! Map) return;
      final rawCount = result["unreadCount"];
      final count = rawCount is num
          ? rawCount.toInt()
          : int.tryParse(rawCount?.toString() ?? "") ?? 0;
      if (count != _unreadNotifications) {
        setState(() => _unreadNotifications = count);
      }
    } catch (_) {
      // A temporary API failure should not interrupt the storefront.
    }
  }

  Future<void> _connectNotificationRealtime(
    ApiClient api,
    String userId,
  ) async {
    await _notificationRealtime.disconnect();
    if (!mounted || _notificationUserId != userId) return;
    await _notificationRealtime.connect(
      api: api,
      userId: userId,
      onNotification: () => unawaited(_refreshUnreadNotifications(api)),
    );
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final result = await Future.wait([
        _api.get("/api/catalog/hero"),
        _api.get("/api/tiles"),
        _api.get("/api/trust-badges/active"),
        _api.get("/api/catalog/blocks?location=Home"),
      ]);
      List<Map<String, dynamic>> listOf(dynamic value) => value is List
          ? value.whereType<Map<String, dynamic>>().toList()
          : <Map<String, dynamic>>[];
      if (!mounted) return;
      setState(() {
        _heroes = listOf(result[0]);
        _tiles = listOf(result[1]);
        _badges = listOf(result[2]);
        _blocks = listOf(result[3]);
        _loading = false;
      });
      unawaited(_resolveMissingTabContent(listOf(result[3])));
    } on ApiException catch (e) {
      if (mounted) {
        setState(() {
          _error = e.message;
          _loading = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _error = "Could not load the storefront.";
          _loading = false;
        });
      }
    }
  }

  Future<void> _resolveMissingTabContent(
    List<Map<String, dynamic>> blocks,
  ) async {
    final jobs = <Future<void>>[];
    for (final resolved in blocks) {
      final block = resolved["block"];
      final sourceItems = resolved["items"];
      if (block is! Map<String, dynamic> ||
          block["display"] != "carousel-tabs" ||
          resolved["tabs"] is List ||
          sourceItems is! List) {
        continue;
      }
      for (final item in sourceItems.whereType<Map<String, dynamic>>()) {
        final key = _tabContentKey(block, item);
        if (_tabContent.containsKey(key) || _loadingTabContent.contains(key)) {
          continue;
        }
        _loadingTabContent.add(key);
        jobs.add(() async {
          List<Map<String, dynamic>> content;
          try {
            content = await _resolveTabItem(item);
          } catch (_) {
            content = [item];
          }
          if (!mounted) return;
          setState(() {
            _tabContent[key] = content;
            _loadingTabContent.remove(key);
          });
        }());
      }
    }
    if (jobs.isNotEmpty) setState(() {});
    await Future.wait(jobs);
  }

  String _tabContentKey(
    Map<String, dynamic> block,
    Map<String, dynamic> item,
  ) =>
      "${block["_id"] ?? block["name"]}:"
      "${item["contentType"] ?? "Content"}:${item["_id"] ?? item["name"]}";

  Future<List<Map<String, dynamic>>> _resolveTabItem(
    Map<String, dynamic> item,
  ) async {
    final id = item["_id"]?.toString() ?? "";
    switch (item["contentType"]?.toString()) {
      case "Product":
      case "Page":
        return [item];
      case "Collection":
        final raw = await _api.get(
          "/api/catalog/collections?id=${Uri.encodeQueryComponent(id)}",
        );
        if (raw is List) {
          for (final entry in raw.whereType<Map<String, dynamic>>()) {
            final collection = entry["collection"];
            final collectionId = collection is Map
                ? (collection["_id"] ?? "").toString()
                : "";
            if (collectionId == id && entry["items"] is List) {
              return (entry["items"] as List)
                  .whereType<Map<String, dynamic>>()
                  .toList();
            }
          }
        }
        return const [];
      case "Category":
        final raw = await _api.get(
          "/api/catalog/products?categoryId=${Uri.encodeQueryComponent(id)}&page=1&pageSize=60",
        );
        final products = raw is Map ? raw["products"] : null;
        return products is List
            ? products.whereType<Map<String, dynamic>>().toList()
            : const [];
      case "Brand":
        final raw = await _api.get(
          "/api/catalog/brands/${Uri.encodeComponent(id)}/products",
        );
        return raw is List
            ? raw.whereType<Map<String, dynamic>>().toList()
            : const [];
      case "Promotion":
        final rawProducts = item["items"] ?? item["products"];
        return rawProducts is List
            ? rawProducts.whereType<Map<String, dynamic>>().toList()
            : [item];
      default:
        return [item];
    }
  }

  @override
  Widget build(BuildContext context) {
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle(
        statusBarColor: Theme.of(context).colorScheme.primary,
        statusBarIconBrightness: Brightness.light,
        statusBarBrightness: Brightness.dark,
      ),
      child: Scaffold(
        body: RefreshIndicator(onRefresh: _load, child: _body()),
      ),
    );
  }

  Widget _body() {
    if (_loading) {
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        children: const [
          SizedBox(height: 180),
          Center(child: CircularProgressIndicator()),
        ],
      );
    }
    if (_error != null && _heroes.isEmpty && _blocks.isEmpty) {
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(24),
        children: [
          const SizedBox(height: 80),
          const Icon(Icons.cloud_off_outlined, size: 56),
          const SizedBox(height: 16),
          Text(_error!, textAlign: TextAlign.center),
          const SizedBox(height: 16),
          Center(
            child: FilledButton(onPressed: _load, child: const Text("Retry")),
          ),
        ],
      );
    }
    // Keep the search field centered over the visible header edge.
    final topInset = MediaQuery.paddingOf(context).top;
    final headerSurfaceHeight = topInset + 84.0;
    final headerHeight = headerSurfaceHeight + 24.0;
    return CustomScrollView(
      physics: const AlwaysScrollableScrollPhysics(),
      slivers: [
        SliverPersistentHeader(
          pinned: true,
          delegate: _HomeHeaderDelegate(
            height: headerHeight,
            child: _headerWithSearch(
              topInset: topInset,
              surfaceHeight: headerSurfaceHeight,
              height: headerHeight,
            ),
          ),
        ),
        if (_badges.isNotEmpty)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.only(top: 12),
              child: _trustBadges(),
            ),
          ),
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.only(top: 12),
            child: _hero(),
          ),
        ),
        if (_tiles.isNotEmpty)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.only(top: 18),
              child: _tileStrip(),
            ),
          ),
        for (final block in _blocks)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.only(top: 18),
              child: _contentBlock(block),
            ),
          ),
        const SliverToBoxAdapter(child: SizedBox(height: 32)),
      ],
    );
  }

  Widget _headerWithSearch({
    required double topInset,
    required double surfaceHeight,
    required double height,
  }) {
    return SizedBox(
      height: height,
      child: Stack(
        children: [
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            height: surfaceHeight,
            child: _header(),
          ),
          Positioned(left: 0, right: 0, bottom: 0, child: _searchBar()),
        ],
      ),
    );
  }

  Widget _header() {
    final auth = AuthScope.of(context);
    final user = auth.user;
    final rawName = (user?.displayName ?? "").trim();
    final fallbackName = (user?.email ?? "").split("@").first.trim();
    final displayName = rawName.isNotEmpty ? rawName : fallbackName;
    final firstName = displayName.split(RegExp(r"\s+")).first;
    final signedIn = user != null;
    return Container(
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.primary,
        borderRadius: const BorderRadius.vertical(bottom: Radius.circular(20)),
        boxShadow: const [
          BoxShadow(
            color: Color(0x1207305E),
            blurRadius: 12,
            offset: Offset(0, 4),
          ),
        ],
      ),
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          12,
          MediaQuery.paddingOf(context).top,
          6,
          0,
        ),
        child: Row(
          children: [
            Expanded(
              child: InkWell(
                onTap: widget.onOpenProfile,
                borderRadius: BorderRadius.circular(24),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      CircleAvatar(
                        radius: 17,
                        backgroundColor: Theme.of(context).colorScheme.onPrimary
                            .withValues(alpha: 0.16),
                        child: signedIn
                            ? Text(
                                firstName.isEmpty
                                    ? "?"
                                    : firstName.substring(0, 1).toUpperCase(),
                                style: TextStyle(
                                  color: Theme.of(context)
                                      .colorScheme
                                      .onPrimary,
                                  fontSize: 14,
                                  fontWeight: FontWeight.w800,
                                ),
                              )
                            : Icon(
                                Icons.person_outline,
                                size: 20,
                                color: Theme.of(context).colorScheme.onPrimary,
                              ),
                      ),
                      const SizedBox(width: 9),
                      Expanded(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              signedIn ? "Welcome back" : "Welcome",
                              style: TextStyle(
                                color: Theme.of(context).colorScheme.onPrimary
                                    .withValues(alpha: 0.7),
                                fontSize: 10.5,
                                fontWeight: FontWeight.w500,
                                height: 1.1,
                              ),
                            ),
                            const SizedBox(height: 1),
                            SizedBox(
                              height: 18,
                              child: Text(
                                signedIn
                                    ? (firstName.isEmpty
                                          ? "Customer"
                                          : firstName)
                                    : "Sign in",
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: Theme.of(context)
                                      .colorScheme
                                      .onPrimary,
                                  fontSize: 14.5,
                                  fontWeight: FontWeight.w800,
                                  height: 1.1,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            IconButton(
              tooltip: "Notifications",
              onPressed: _showNotifications,
              icon: Badge(
                isLabelVisible: _unreadNotifications > 0,
                label: Text(
                  _unreadNotifications > 99 ? "99+" : "$_unreadNotifications",
                ),
                child: const Icon(Icons.notifications_none_rounded, size: 24),
              ),
              color: Theme.of(context).colorScheme.onPrimary,
              padding: EdgeInsets.zero,
              alignment: Alignment.centerRight,
              constraints: const BoxConstraints.tightFor(width: 38, height: 40),
            ),
          ],
        ),
      ),
    );
  }

  Widget _searchBar() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14),
      child: Material(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        elevation: 3,
        shadowColor: const Color(0x3307305E),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: widget.onOpenSearch,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 9, 8, 9),
            child: Row(
              children: [
                const Icon(
                  Icons.search_rounded,
                  size: 20,
                  color: Color(0xFF07305E),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    "Search products and categories",
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13.5,
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
                const Icon(
                  Icons.tune_rounded,
                  size: 18,
                  color: Color(0xFF07305E),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _trustBadges() {
    return SizedBox(
      height: 42,
      child: ListView.separated(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        scrollDirection: Axis.horizontal,
        itemCount: _badges.length,
        separatorBuilder: (_, _) => const SizedBox(width: 8),
        itemBuilder: (context, index) {
          final badge = _badges[index];
          return Chip(
            backgroundColor: Colors.white,
            side: BorderSide.none,
            avatar: const Icon(
              Icons.verified_outlined,
              size: 16,
              color: Color(0xFF07305E),
            ),
            label: Text(
              badge["title"]?.toString() ??
                  badge["name"]?.toString() ??
                  "Trusted",
            ),
            labelStyle: const TextStyle(
              color: Color(0xFF07305E),
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
            ),
          );
        },
      ),
    );
  }

  void _showNotifications() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => NotificationsScreen(
          onUpdated: () {
            if (mounted) {
              unawaited(_refreshUnreadNotifications(AuthScope.of(context).api));
            }
          },
          onSignIn: widget.onOpenProfile,
        ),
      ),
    );
  }

  Widget _hero() {
    if (_heroes.isEmpty) {
      return Container(
        margin: const EdgeInsets.symmetric(horizontal: 12),
        height: 180,
        padding: const EdgeInsets.all(24),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(24),
          gradient: const LinearGradient(
            colors: [Color(0xFF174574), Color(0xFF24517D)],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
        ),
        child: const Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.end,
          children: [
            Text(
              "Tech that moves with you.",
              style: TextStyle(
                color: Colors.white,
                fontSize: 26,
                fontWeight: FontWeight.w800,
              ),
            ),
            SizedBox(height: 8),
            Text(
              "Discover accessories, audio and everyday essentials.",
              style: TextStyle(color: Colors.white70, fontSize: 14),
            ),
          ],
        ),
      );
    }
    return SizedBox(
      height: 190,
      child: PageView.builder(
        controller: _pages,
        itemCount: _heroes.length,
        itemBuilder: (context, index) {
          final hero = _heroes[index];
          final image = hero["imageUrl"]?.toString();
          final cta = hero["cta_text"]?.toString();
          final ctaLink = hero["cta_link"]?.toString() ?? "";
          final imageAbove = hero["imagePosition"]?.toString() == "above";
          final title = hero["title"]?.toString() ?? "Novaorizon";
          final description = hero["description"]?.toString() ?? "";

          Widget heroImage() {
            if (image == null || image.isEmpty) return const SizedBox.shrink();
            return Image.network(
              image,
              fit: BoxFit.contain,
              alignment: Alignment.centerRight,
              errorBuilder: (_, _, _) => const SizedBox.shrink(),
            );
          }

          return Container(
            margin: const EdgeInsets.symmetric(horizontal: 12),
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(24),
              color: const Color(0xFF174574),
            ),
            child: Stack(
              fit: StackFit.expand,
              children: [
                if (!imageAbove)
                  Positioned(
                    top: 0,
                    bottom: 0,
                    right: 0,
                    width: MediaQuery.sizeOf(context).width * 0.5,
                    child: heroImage(),
                  ),
                const DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [Color(0xFF174574), Color(0x00174574)],
                      begin: Alignment.centerLeft,
                      end: Alignment.centerRight,
                    ),
                  ),
                ),
                if (imageAbove)
                  Positioned(
                    top: 0,
                    bottom: 0,
                    right: 0,
                    width: MediaQuery.sizeOf(context).width * 0.5,
                    child: heroImage(),
                  ),
                Align(
                  alignment: Alignment.centerLeft,
                  child: FractionallySizedBox(
                    widthFactor: 0.56,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 18),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text(
                            title,
                            maxLines: 3,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 22,
                              fontWeight: FontWeight.w800,
                              height: 1.08,
                            ),
                          ),
                          if (description.isNotEmpty) ...[
                            const SizedBox(height: 6),
                            Text(
                              description,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Colors.white70,
                                fontSize: 12.5,
                                height: 1.3,
                              ),
                            ),
                          ],
                          if (cta != null && cta.isNotEmpty) ...[
                            const SizedBox(height: 12),
                            FilledButton(
                              style: FilledButton.styleFrom(
                                backgroundColor: const Color(0xFFF4B740),
                                foregroundColor: const Color(0xFF07305E),
                                minimumSize: const Size(0, 36),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 16,
                                ),
                              ),
                              onPressed: () {
                                if (ctaLink.isNotEmpty) {
                                  unawaited(_openContentLink(ctaLink));
                                  return;
                                }
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(
                                    content: Text(
                                      "This promotion has no destination yet.",
                                    ),
                                  ),
                                );
                              },
                              child: Text(
                                cta,
                                style: const TextStyle(fontSize: 13),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _tileStrip() {
    return SizedBox(
      height: 56,
      child: ListView.separated(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        scrollDirection: Axis.horizontal,
        itemCount: _tiles.length,
        separatorBuilder: (_, _) => const SizedBox(width: 8),
        itemBuilder: (context, index) {
          final tile = _tiles[index];
          final backgroundImage = tile["backgroundImage"]?.toString();
          final iconImage = tile["imageUrl"]?.toString();
          final background = _color(tile["backgroundColor"]);
          final hasBackground =
              (backgroundImage != null && backgroundImage.isNotEmpty) ||
              background != null;
          final title = tile["title"]?.toString() ?? "";
          final tileLink = tile["link"]?.toString() ?? "";

          return SizedBox(
            width: 132,
            child: Material(
              color: Colors.transparent,
              child: InkWell(
                borderRadius: BorderRadius.circular(14),
                onTap: () {
                  if (tileLink.isNotEmpty) {
                    unawaited(_openContentLink(tileLink));
                    return;
                  }
                  ScaffoldMessenger.of(context)
                      .showSnackBar(SnackBar(content: Text(title)));
                },
                child: Container(
                  height: 52,
                  padding: const EdgeInsets.symmetric(horizontal: 9),
                  decoration: BoxDecoration(
                    color: background ?? (hasBackground ? null : Colors.white),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      if (backgroundImage != null && backgroundImage.isNotEmpty)
                        Image.network(
                          backgroundImage,
                          fit: BoxFit.cover,
                          errorBuilder: (_, _, _) => const SizedBox.shrink(),
                        ),
                      if (hasBackground)
                        Container(color: Colors.black.withValues(alpha: 0.30)),
                      Row(
                        children: [
                          if (iconImage != null && iconImage.isNotEmpty)
                            ClipRRect(
                              borderRadius: BorderRadius.circular(6),
                              child: Image.network(
                                iconImage,
                                width: 22,
                                height: 22,
                                fit: BoxFit.contain,
                                errorBuilder: (_, _, _) => Icon(
                                  Icons.grid_view_rounded,
                                  size: 18,
                                  color: hasBackground
                                      ? Colors.white
                                      : const Color(0xFF07305E),
                                ),
                              ),
                            )
                          else
                            Icon(
                              Icons.grid_view_rounded,
                              size: 18,
                              color: hasBackground
                                  ? Colors.white
                                  : const Color(0xFF07305E),
                            ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              title,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: hasBackground
                                    ? Colors.white
                                    : const Color(0xFF07305E),
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  void _openHomeItem(Map<String, dynamic> item) {
    final productId = item["_id"]?.toString() ?? "";
    final isProduct = item["contentType"]?.toString() == "Product";
    if (isProduct && productId.isNotEmpty) {
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => ProductDetailScreen(productId: productId),
        ),
      );
      return;
    }
    unawaited(ContentNavigator.open(context, item));
  }

  Widget _contentBlock(Map<String, dynamic> resolved) {
    final block = resolved["block"];
    final rawItems = resolved["items"];
    final items = rawItems is List
        ? rawItems.whereType<Map<String, dynamic>>().toList()
        : <Map<String, dynamic>>[];
    if (block is! Map<String, dynamic> || items.isEmpty) {
      return const SizedBox.shrink();
    }

    final heading = block["heading"] is Map
        ? Map<String, dynamic>.from(block["heading"] as Map)
        : <String, dynamic>{};
    final config = block["displayConfig"] is Map
        ? Map<String, dynamic>.from(block["displayConfig"] as Map)
        : <String, dynamic>{};
    final sourceStyles = block["sourceStyles"] is Map
        ? Map<String, dynamic>.from(block["sourceStyles"] as Map)
        : <String, dynamic>{};
    final cta = block["cta"] is Map
        ? Map<String, dynamic>.from(block["cta"] as Map)
        : <String, dynamic>{};
    final title = heading["title"]?.toString() ?? "";
    final subtitle = heading["subtitle"]?.toString() ?? "";
    final showHeading = heading["showHeading"] != false;
    final display = block["display"]?.toString() ?? "grid";
    final ratio = contentRatioValue(config["cardRatio"]);
    final gap = _number(config["gap"] ?? 12).toDouble().clamp(0, 64).toDouble();
    final columns = _number(config["columns"] ?? 4).toInt().clamp(1, 6).toInt();
    final cardSize = config["cardSize"]?.toString() ?? "md";
    final viewportWidth = MediaQuery.sizeOf(context).width;
    final cardWidth = carouselCardWidth(cardSize, viewportWidth);
    final background = _color(config["backgroundColor"]);
    final textColor = _color(config["textColor"]);
    final theme = config["theme"]?.toString();
    final effectiveBackground =
        background ?? (theme == "dark" ? const Color(0xFF171717) : null);
    final effectiveText = textColor ?? (theme == "dark" ? Colors.white : null);
    final titlePosition = config["titlePosition"]?.toString() ?? "below";
    final imagePosition = config["imagePosition"]?.toString() ?? "center";
    final borderless = config["borderless"] == true;
    final rounded = config["rounded"] != false;
    final shadow = config["shadow"] == true;
    final showDescription = sourceStyles["manualShowDescription"] != false;
    final showCount = sourceStyles["collectionShowItemCount"] == true;
    final countPosition =
        sourceStyles["collectionCountPosition"]?.toString() ?? "subline";
    final showCta =
        cta["style"] != null &&
        cta["style"] != "none" &&
        (cta["link"]?.toString().isNotEmpty ?? false);
    final titleText = showCount && countPosition == "subline"
        ? "$title · ${items.length}"
        : title;

    Widget card(
      Map<String, dynamic> item, {
      double? width,
      double? cardRatio,
      String? position,
    }) => StorefrontCard(
      item: item,
      ratio: cardRatio ?? ratio,
      width: width ?? cardWidth,
      titlePosition: position ?? titlePosition,
      imagePosition: imagePosition,
      borderless: borderless,
      rounded: rounded,
      shadow: shadow,
      textColor: effectiveText,
      showDescription: showDescription,
      circle: config["cardShape"] == "circle",
      bare: sourceStyles["manualCardVariant"] == "bare",
      onTap: () => _openHomeItem(item),
    );

    final tabs = resolved["tabs"] is List
        ? (resolved["tabs"] as List).whereType<Map<String, dynamic>>().toList()
        : [
            for (final item in items)
              (() {
                final key = _tabContentKey(block, item);
                final hasContent = _tabContent.containsKey(key);
                return <String, dynamic>{
                  "name": item["name"]?.toString() ?? "Item",
                  "items":
                      _tabContent[key] ??
                      ((item["contentType"] == "Product" ||
                              item["contentType"] == "Page")
                          ? [item]
                          : <Map<String, dynamic>>[]),
                  "loading": !hasContent && _loadingTabContent.contains(key),
                };
              })(),
          ];

    Widget horizontalCards(
      List<Map<String, dynamic>> rows, {
      double? width,
      String? position,
    }) => SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (var i = 0; i < rows.length; i++) ...[
            if (i > 0) SizedBox(width: gap),
            card(rows[i], width: width, position: position),
          ],
        ],
      ),
    );

    Widget body;
    switch (display) {
      case "carousel-tabs":
        body = TabbedContentRail(
          tabs: tabs,
          cardWidth: cardWidth,
          gap: gap,
          cardBuilder: (item) => card(item),
        );
        break;
      case "carousel":
        body = horizontalCards(items);
        break;
      case "slides":
        body = horizontalCards(
          items,
          width: math.min(viewportWidth * .85, 420),
          position: "overlay-bottom",
        );
        break;
      case "list":
        body = Column(
          children: [
            for (final item in items)
              ContentListTile(
                item: item,
                borderless: borderless,
                rounded: rounded,
                shadow: shadow,
                textColor: effectiveText,
                onTap: () => _openHomeItem(item),
              ),
          ],
        );
        break;
      case "hero":
        body = LayoutBuilder(
          builder: (context, constraints) {
            final rest = items.skip(1).take(2).toList();
            if (constraints.maxWidth < 1024) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  card(
                    items.first,
                    width: constraints.maxWidth,
                    position: "hidden",
                  ),
                  for (final item in rest) ...[
                    SizedBox(height: gap),
                    card(item, width: constraints.maxWidth),
                  ],
                ],
              );
            }
            final mainWidth = (constraints.maxWidth - gap) * 2 / 3;
            final sideWidth = constraints.maxWidth - gap - mainWidth;
            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: mainWidth,
                  child: card(
                    items.first,
                    width: mainWidth,
                    position: "hidden",
                  ),
                ),
                SizedBox(width: gap),
                SizedBox(
                  width: sideWidth,
                  child: Column(
                    children: [
                      for (var i = 0; i < rest.length; i++) ...[
                        if (i > 0) SizedBox(height: gap),
                        card(rest[i], width: sideWidth),
                      ],
                    ],
                  ),
                ),
              ],
            );
          },
        );
        break;
      case "bento":
        body = LayoutBuilder(
          builder: (context, constraints) {
            final wide = constraints.maxWidth >= 768;
            final gridColumns = wide ? 4 : 2;
            final rowHeight = wide ? 190.0 : 150.0;
            final cellWidth =
                (constraints.maxWidth - gap * (gridColumns - 1)) / gridColumns;
            final featureWidth = cellWidth * 2 + gap;
            final featureHeight = rowHeight * 2 + gap;
            final radius = rounded ? 16.0 : 0.0;
            final rest = items.skip(1).take(4).toList();
            Widget tile(
              Map<String, dynamic> item,
              double width,
              double height,
              bool isFeature,
            ) => StorefrontBentoCard(
              item: item,
              width: width,
              height: height,
              feature: isFeature,
              radius: radius,
              onTap: () => _openHomeItem(item),
            );

            if (!wide) {
              return Column(
                children: [
                  tile(items.first, constraints.maxWidth, featureHeight, true),
                  if (rest.isNotEmpty) ...[
                    SizedBox(height: gap),
                    Wrap(
                      spacing: gap,
                      runSpacing: gap,
                      children: [
                        for (final item in rest)
                          tile(item, cellWidth, rowHeight, false),
                      ],
                    ),
                  ],
                ],
              );
            }

            final sideWidth = constraints.maxWidth - featureWidth - gap;
            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                tile(items.first, featureWidth, featureHeight, true),
                SizedBox(width: gap),
                SizedBox(
                  width: sideWidth,
                  child: Column(
                    children: [
                      Row(
                        children: [
                          for (var i = 0; i < rest.length && i < 2; i++) ...[
                            if (i > 0) SizedBox(width: gap),
                            tile(rest[i], cellWidth, rowHeight, false),
                          ],
                        ],
                      ),
                      if (rest.length > 2) ...[
                        SizedBox(height: gap),
                        Row(
                          children: [
                            for (var i = 2; i < rest.length && i < 4; i++) ...[
                              if (i > 2) SizedBox(width: gap),
                              tile(rest[i], cellWidth, rowHeight, false),
                            ],
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            );
          },
        );
        break;
      case "masonry":
        body = LayoutBuilder(
          builder: (context, constraints) {
            final masonryColumns = masonryColumnCount(constraints.maxWidth);
            final columnCount = math.min(masonryColumns, items.length);
            final itemWidth =
                (constraints.maxWidth - gap * (columnCount - 1)) / columnCount;
            final perColumn = (items.length / columnCount).ceil();
            final buckets = List.generate(
              columnCount,
              (_) => <Map<String, dynamic>>[],
            );
            for (var index = 0; index < items.length; index++) {
              final bucket = math.min(index ~/ perColumn, columnCount - 1);
              buckets[bucket].add(items[index]);
            }
            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (var column = 0; column < columnCount; column++) ...[
                  if (column > 0) SizedBox(width: gap),
                  Expanded(
                    child: Column(
                      children: [
                        for (var i = 0; i < buckets[column].length; i++) ...[
                          if (i > 0) SizedBox(height: gap),
                          card(buckets[column][i], width: itemWidth),
                        ],
                      ],
                    ),
                  ),
                ],
              ],
            );
          },
        );
        break;
      case "grid":
      default:
        body = LayoutBuilder(
          builder: (context, constraints) {
            final gridColumns = responsiveGridColumns(
              columns,
              constraints.maxWidth,
            );
            final itemWidth =
                (constraints.maxWidth - gap * (gridColumns - 1)) / gridColumns;
            return Wrap(
              spacing: gap,
              runSpacing: gap,
              children: [
                for (final item in items) card(item, width: itemWidth),
              ],
            );
          },
        );
        break;
    }

    final horizontal =
        display == "carousel" ||
        display == "carousel-tabs" ||
        display == "slides";
    return Container(
      padding: EdgeInsets.symmetric(
        vertical: 8,
        horizontal: horizontal ? 0 : 12,
      ),
      decoration: BoxDecoration(
        color: effectiveBackground,
        borderRadius: BorderRadius.circular(rounded ? 16 : 0),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if ((showHeading && titleText.isNotEmpty) || showCta)
            Padding(
              padding: EdgeInsets.fromLTRB(
                horizontal ? 12 : 0,
                0,
                horizontal ? 12 : 0,
                12,
              ),
              child: ContentSectionHeading(
                title: titleText,
                subtitle: subtitle,
                showTitle: showHeading,
                ctaStyle: cta["style"]?.toString() ?? "none",
                ctaLabel: cta["text"]?.toString().isNotEmpty == true
                    ? cta["text"].toString()
                    : "Explore",
                showCta: showCta,
                onCta: () => _openContentLink(cta["link"].toString()),
                extra: showCount && countPosition == "badge"
                    ? Chip(
                        label: Text("${items.length}"),
                        visualDensity: VisualDensity.compact,
                      )
                    : null,
                textColor: effectiveText,
              ),
            ),
          body,
        ],
      ),
    );
  }

  Future<void> _openContentLink(String value) async {
    await ContentNavigator.openHref(context, value);
  }
}

class _HomeHeaderDelegate extends SliverPersistentHeaderDelegate {
  const _HomeHeaderDelegate({required this.height, required this.child});

  final double height;
  final Widget child;

  @override
  double get minExtent => height;

  @override
  double get maxExtent => height;

  @override
  Widget build(
    BuildContext context,
    double shrinkOffset,
    bool overlapsContent,
  ) => child;

  @override
  bool shouldRebuild(covariant _HomeHeaderDelegate oldDelegate) =>
      oldDelegate.height != height || oldDelegate.child != child;
}

num _number(dynamic value) =>
    value is num ? value : num.tryParse(value?.toString() ?? "") ?? 0;

Color? _color(dynamic value) {
  final raw = value?.toString().replaceAll("#", "") ?? "";
  if (raw.length != 6) return null;
  final parsed = int.tryParse("FF$raw", radix: 16);
  return parsed == null ? null : Color(parsed);
}
