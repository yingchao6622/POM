import 'json.dart';

class AlertEvent {
  final num id;
  final String deviceId;
  final String rule;
  final String level;
  final String message;
  final DateTime? timestamp;
  AlertEvent.fromJson(Json j)
      : id = n(j['id']),
        deviceId = str(j['device_id']),
        rule = str(j['rule']),
        level = str(j['level']),
        message = str(j['message']),
        timestamp = date(j['timestamp']);
}
