import "package:flutter/foundation.dart" show kIsWeb;
import "package:pusher_channels_flutter/pusher_channels_flutter.dart";

import "api_client.dart";

class NotificationRealtimeService {
  final PusherChannelsFlutter _pusher = PusherChannelsFlutter.getInstance();
  ApiClient? _api;
  String? _channelName;
  Future<void>? _activeConnect;
  int _generation = 0;
  bool _initialized = false;
  void Function()? _onNotification;

  Future<void> connect({
    required ApiClient api,
    required String userId,
    required void Function() onNotification,
  }) async {
    if (kIsWeb) return;
    final active = _activeConnect;
    if (active != null) await active;
    final generation = ++_generation;
    _api = api;
    _onNotification = onNotification;
    final operation = _connect(
      api: api,
      userId: userId,
      generation: generation,
    );
    _activeConnect = operation;
    try {
      await operation;
    } finally {
      if (identical(_activeConnect, operation)) _activeConnect = null;
    }
  }

  Future<void> _connect({
    required ApiClient api,
    required String userId,
    required int generation,
  }) async {
    try {
      final config = await api.get("/api/notifications/realtime-config");
      if (generation != _generation ||
          config is! Map<String, dynamic> ||
          config["enabled"] != true) {
        return;
      }
      final key = config["key"]?.toString() ?? "";
      final cluster = config["cluster"]?.toString() ?? "";
      if (key.isEmpty || cluster.isEmpty) return;

      if (!_initialized) {
        await _pusher.init(
          apiKey: key,
          cluster: cluster,
          useTLS: true,
          onAuthorizer: _authorize,
          onEvent: _handleEvent,
          onError: (_, _, _) {},
        );
        _initialized = true;
      }
      if (generation != _generation) return;

      final channel = "private-user-$userId-notifications";
      if (_channelName != channel) {
        if (_channelName != null) {
          await _pusher.unsubscribe(channelName: _channelName!);
        }
        if (generation != _generation) return;
        _channelName = channel;
        await _pusher.subscribe(channelName: channel);
      }
      if (generation == _generation) await _pusher.connect();
    } catch (_) {
      // The persisted inbox remains available if realtime is offline.
    }
  }

  Future<dynamic> _authorize(
    String channelName,
    String socketId,
    dynamic options,
  ) async {
    final api = _api;
    if (api == null) throw StateError("Notification session is unavailable.");
    final response = await api.post(
      "/api/notifications/pusher/auth",
      body: {"socket_id": socketId, "channel_name": channelName},
    );
    if (response is! Map<String, dynamic> || response["auth"] == null) {
      throw const ApiException("Could not authorize notification updates.");
    }
    return response;
  }

  void _handleEvent(PusherEvent event) {
    if (event.eventName == "new-notification") _onNotification?.call();
  }

  Future<void> disconnect() async {
    _generation++;
    _onNotification = null;
    final active = _activeConnect;
    if (active != null) {
      try {
        await active;
      } catch (_) {}
      if (identical(_activeConnect, active)) _activeConnect = null;
    }
    if (_channelName != null) {
      try {
        await _pusher.unsubscribe(channelName: _channelName!);
      } catch (_) {}
      _channelName = null;
    }
    if (_initialized) {
      try {
        await _pusher.disconnect();
      } catch (_) {}
    }
    _api = null;
  }
}
