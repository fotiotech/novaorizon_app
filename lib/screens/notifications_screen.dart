import "dart:async";

import "package:material_ui/material_ui.dart";

import "../auth_scope.dart";
import "../i18n/i18n.dart";
import "../services/app_settings.dart";
import "../navigation/content_navigator.dart";
import "../services/api_client.dart";
import "order_detail_screen.dart";

class NotificationsScreen extends StatefulWidget {
  const NotificationsScreen({super.key, this.onUpdated, this.onSignIn});

  final VoidCallback? onUpdated;
  final VoidCallback? onSignIn;

  @override
  State<NotificationsScreen> createState() => _NotificationsScreenState();
}

class _NotificationsScreenState extends State<NotificationsScreen>
    with WidgetsBindingObserver {
  final List<Map<String, dynamic>> _notifications = [];
  Timer? _refreshTimer;
  String? _userId;
  String? _error;
  int _unreadCount = 0;
  bool _loading = true;
  bool _refreshing = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _userId != null) {
      unawaited(_load(silent: true));
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final auth = AuthScope.of(context);
    if (_userId == auth.user?.id) return;
    _userId = auth.user?.id;
    _refreshTimer?.cancel();
    _notifications.clear();
    _unreadCount = 0;
    if (_userId == null) {
      setState(() {
        _loading = false;
      });
      return;
    }
    unawaited(_load());
    _refreshTimer = Timer.periodic(
      const Duration(seconds: 30),
      (_) => _load(silent: true),
    );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _refreshTimer?.cancel();
    super.dispose();
  }

  Future<void> _load({bool silent = false}) async {
    if (!mounted) return;
    final auth = AuthScope.of(context);
    if (!auth.isAuthenticated) return;
    final api = auth.api;
    if (silent) {
      _refreshing = true;
    } else {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      final result = await api.get("/api/notifications?limit=50");
      if (!mounted) return;
      final entries = result is Map && result["notifications"] is List
          ? (result["notifications"] as List)
                .whereType<Map<String, dynamic>>()
                .toList()
          : <Map<String, dynamic>>[];
      setState(() {
        _notifications
          ..clear()
          ..addAll(entries);
        _unreadCount = _number(result is Map ? result["unreadCount"] : null);
        _loading = false;
        _refreshing = false;
        _error = null;
      });
      widget.onUpdated?.call();
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _refreshing = false;
        _error = e.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _refreshing = false;
        _error = tr(_locale, "app.notifications.loadError");
      });
    }
  }

  Future<void> _openNotification(Map<String, dynamic> notification) async {
    final api = AuthScope.of(context).api;
    final id = notification["_id"]?.toString();
    final rawData = notification["data"];
    final orderNumber =
        notification["orderNumber"]?.toString() ??
        (rawData is Map ? rawData["orderNumber"]?.toString() : null);
    if (id != null && notification["isRead"] != true) {
      try {
        final encodedId = Uri.encodeComponent(id);
        await api.patch("/api/notifications/$encodedId/read");
      } catch (_) {}
      if (!mounted) return;
      setState(() {
        notification["isRead"] = true;
        if (_unreadCount > 0) _unreadCount--;
      });
      widget.onUpdated?.call();
    }
    if (!mounted) return;
    final contentLink = rawData is Map
        ? (rawData["href"] ?? rawData["url"] ?? rawData["link"])?.toString()
        : null;
    if (contentLink != null && contentLink.isNotEmpty) {
      await ContentNavigator.openHref(context, contentLink);
      if (mounted) await _load(silent: true);
      return;
    }
    if (orderNumber == null || orderNumber.isEmpty) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => OrderDetailScreen(orderNumber: orderNumber, api: api),
      ),
    );
    if (mounted) await _load(silent: true);
  }

  Future<void> _markAllRead() async {
    if (_unreadCount == 0) return;
    try {
      await AuthScope.of(context).api.patch("/api/notifications/read-all");
      if (!mounted) return;
      setState(() {
        for (final notification in _notifications) {
          notification["isRead"] = true;
        }
        _unreadCount = 0;
      });
      widget.onUpdated?.call();
    } on ApiException catch (error) {
      if (mounted) _showActionError(error.message);
    } catch (_) {
      if (mounted) {
        _showActionError(tr(_locale, "app.notifications.markAllError"));
      }
    }
  }

  Future<void> _deleteNotification(Map<String, dynamic> notification) async {
    final id = notification["_id"]?.toString();
    if (id == null || id.isEmpty) return;
    try {
      await AuthScope.of(context).api
          .delete("/api/notifications/${Uri.encodeComponent(id)}");
      if (!mounted) return;
      setState(() {
        _notifications.removeWhere((entry) => entry["_id"]?.toString() == id);
        if (notification["isRead"] != true && _unreadCount > 0) {
          _unreadCount--;
        }
      });
      widget.onUpdated?.call();
    } on ApiException catch (error) {
      if (mounted) _showActionError(error.message);
    } catch (_) {
      if (mounted) _showActionError(tr(_locale, "app.notifications.removeError"));
    }
  }

  void _showActionError(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message), behavior: SnackBarBehavior.floating),
    );
  }

  String get _locale => normalizeLocale(AppSettingsScope.of(context).language);

  @override
  Widget build(BuildContext context) {
    final auth = AuthScope.of(context);
    final locale = _locale;
    return Scaffold(
      appBar: AppBar(
        title: Text(tr(locale, "app.notifications.title")),
        actions: [
          if (auth.isAuthenticated)
            if (_unreadCount > 0)
              IconButton(
                tooltip: tr(locale, "app.notifications.markAll"),
                onPressed: _markAllRead,
                icon: const Icon(Icons.mark_email_read_outlined),
              ),
          if (auth.isAuthenticated)
            IconButton(
              tooltip: tr(locale, "app.notifications.refresh"),
              onPressed: _refreshing || _loading ? null : () => _load(),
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
      body: !auth.isAuthenticated
          ? _signInPrompt()
          : _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null && _notifications.isEmpty
          ? _errorState()
          : RefreshIndicator(
              onRefresh: _load,
              child: _notifications.isEmpty
                  ? ListView(
                      physics: const AlwaysScrollableScrollPhysics(),
                      children: [
                        const SizedBox(height: 120),
                        const Icon(
                          Icons.notifications_none_rounded,
                          size: 48,
                          color: Color(0xFF7B8795),
                        ),
                        const SizedBox(height: 12),
                        Center(
                          child: Text(
                            tr(locale, "app.notifications.caughtUp"),
                            style: const TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        const SizedBox(height: 6),
                        Center(
                          child: Text(
                            tr(locale, "app.notifications.emptyHint"),
                          ),
                        ),
                      ],
                    )
                  : ListView.separated(
                      physics: const AlwaysScrollableScrollPhysics(),
                      padding: const EdgeInsets.fromLTRB(12, 12, 12, 24),
                      itemCount: _notifications.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 8),
                      itemBuilder: (context, index) =>
                          _notificationCard(_notifications[index]),
                    ),
            ),
    );
  }

  Widget _notificationCard(Map<String, dynamic> notification) {
    final read = notification["isRead"] == true;
    final title = notification["title"]?.toString().trim();
    final message = notification["message"]?.toString() ?? "";
    final orderNumber = notification["orderNumber"]?.toString();
    final timestamp = _date(notification["timestamp"]);
    return Card(
      margin: EdgeInsets.zero,
      color: read
          ? Theme.of(context).colorScheme.surface
          : Theme.of(context).colorScheme.primaryContainer
                .withValues(alpha: 0.35),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => _openNotification(notification),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              CircleAvatar(
                radius: 21,
                backgroundColor: Theme.of(context).colorScheme.primaryContainer,
                child: Icon(
                  _icon(notification["type"]?.toString()),
                  color: Theme.of(context).colorScheme.primary,
                  size: 21,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            title == null || title.isEmpty
                                ? _fallbackTitle(
                                    notification["type"]?.toString(),
                                    _locale,
                                  )
                                : title,
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                        ),
                        if (!read)
                          Container(
                            width: 8,
                            height: 8,
                            decoration: BoxDecoration(
                              color: Theme.of(context).colorScheme.primary,
                              shape: BoxShape.circle,
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(message),
                    if (orderNumber != null && orderNumber.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Text(
                        tr(
                          _locale,
                          "app.notifications.orderTap",
                          vars: {"order": orderNumber},
                        ),
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: Theme.of(context).colorScheme.primary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                    if (timestamp.isNotEmpty) ...[
                      const SizedBox(height: 5),
                      Text(
                        timestamp,
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              IconButton(
                tooltip: tr(_locale, "app.notifications.deleteTooltip"),
                onPressed: () => _deleteNotification(notification),
                icon: const Icon(Icons.delete_outline_rounded),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _signInPrompt() => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.notifications_none_rounded, size: 44),
          const SizedBox(height: 12),
          Text(tr(_locale, "app.notifications.signInHint")),
          const SizedBox(height: 12),
          FilledButton(
            onPressed: widget.onSignIn,
            child: Text(tr(_locale, "app.notifications.goToProfile")),
          ),
        ],
      ),
    ),
  );

  Widget _errorState() => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(_error!, textAlign: TextAlign.center),
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: () => _load(),
            icon: const Icon(Icons.refresh),
            label: Text(tr(_locale, "app.notifications.tryAgain")),
          ),
        ],
      ),
    ),
  );
}

IconData _icon(String? type) => switch (type) {
  "payment" => Icons.payments_outlined,
  "order" => Icons.local_shipping_outlined,
  _ => Icons.notifications_none_rounded,
};

String _fallbackTitle(String? type, String locale) => switch (type) {
  "payment" => tr(locale, "app.notifications.paymentUpdate"),
  "order" => tr(locale, "app.notifications.orderUpdate"),
  _ => tr(locale, "app.notifications.generic"),
};

int _number(dynamic value) =>
    value is num ? value.toInt() : int.tryParse(value?.toString() ?? "") ?? 0;

String _date(dynamic value) {
  final parsed = value == null ? null : DateTime.tryParse(value.toString());
  if (parsed == null) return "";
  final local = parsed.toLocal();
  final day = local.day.toString().padLeft(2, "0");
  final month = local.month.toString().padLeft(2, "0");
  final year = local.year;
  final hour = local.hour.toString().padLeft(2, "0");
  final minute = local.minute.toString().padLeft(2, "0");
  return "$day/$month/$year · $hour:$minute";
}
