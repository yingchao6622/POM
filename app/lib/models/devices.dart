import 'json.dart';

class Device {
  final String id;
  final String name;
  final String type;
  final bool online;
  final DateTime? lastSeen;
  final num latencyMs;
  final String error;
  Device.fromJson(Json j)
      : id = str(j['id']),
        name = str(j['name']),
        type = str(j['type']),
        online = flag(j['online']),
        lastSeen = date(j['last_seen']),
        latencyMs = n(j['latency_ms']),
        error = str(j['error']);
}
