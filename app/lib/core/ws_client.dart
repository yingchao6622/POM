import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import '../models/models.dart';
import 'api_client.dart';
import 'config.dart';

class WsClient {
  final Config config;
  final void Function(String, String, Json) dispatch;
  final connected = ValueNotifier(false);
  WebSocket? _socket;
  bool _closed = false;
  WsClient(this.config, this.dispatch);
  Future<void> run({String? deviceId}) async {
    int wait = 1;
    while (!_closed) {
      try {
        final uri = config.endpoint([
          'ws',
          'stream'
        ], {
          'channels': 'overview,traffic,logs',
          if (deviceId != null) 'device_id': deviceId
        });
        final s = await WebSocket.connect(
            uri
                .replace(scheme: uri.scheme == 'https' ? 'wss' : 'ws')
                .toString(),
            headers: {
              if (config.token.isNotEmpty)
                'Authorization': 'Bearer ${config.token}'
            });
        if (_closed) {
          s.close();
          return;
        }
        _socket = s..pingInterval = const Duration(seconds: 20);
        wait = 1;
        connected.value = true;
        await for (final raw in s) {
          if (_closed) return;
          try {
            final j = obj(jsonDecode(
                raw is String ? raw : utf8.decode(raw as List<int>)));
            dispatch(str(j['channel']), str(j['device_id']), obj(j['payload']));
          } on FormatException {
            continue;
          }
        }
      } catch (_) {/* REST remains available while reconnecting. */}
      if (_closed) return;
      connected.value = false;
      await Future<void>.delayed(Duration(seconds: wait));
      if (wait < 30) wait = (wait * 2).clamp(1, 30);
    }
  }

  void close() {
    _closed = true;
    _socket?.close();
    connected.dispose();
  }
}

class Session extends ChangeNotifier {
  final Config config;
  final ApiClient api;
  late final WsClient ws;
  final traffic = <String, ValueNotifier<List<Traffic>>>{};
  final logs = <String, ValueNotifier<List<LogEntry>>>{};
  Overview? overview;
  String? error;
  Timer? _timer;
  bool _closed = false, _loading = false;
  Session(this.config) : api = ApiClient(config) {
    ws = WsClient(config, _receive)..run();
    refresh();
    _timer = Timer.periodic(Duration(seconds: config.seconds), (_) {
      if (!ws.connected.value || overview == null) refresh();
    });
  }
  ValueNotifier<List<Traffic>> rates(String id) =>
      traffic.putIfAbsent(id, () => ValueNotifier([]));
  ValueNotifier<List<LogEntry>> journal(String id) =>
      logs.putIfAbsent(id, () => ValueNotifier([]));
  void _receive(String channel, String id, Json data) {
    switch (channel) {
      case 'overview':
        if (data.containsKey('devices')) {
          overview = Overview.fromJson(data);
          error = null;
          notifyListeners();
        }
      case 'traffic':
        final v = rates(id);
        v.value = [
          ...v.value.skip(v.value.length >= 90 ? 1 : 0),
          Traffic.fromJson(data)
        ];
      case 'logs':
        final v = journal(id);
        v.value = [LogEntry.fromJson(data), ...v.value.take(299)];
    }
  }

  Future<void> refresh() async {
    if (_loading || _closed) return;
    _loading = true;
    try {
      final value = await api.overview();
      overview = value;
      error = null;
    } catch (e) {
      error = e.toString();
    }
    _loading = false;
    if (!_closed) notifyListeners();
  }

  @override
  void dispose() {
    _closed = true;
    _timer?.cancel();
    ws.close();
    api.close();
    for (final v in [...traffic.values, ...logs.values]) {
      v.dispose();
    }
    super.dispose();
  }
}
