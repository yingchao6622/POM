import 'json.dart';

class Point {
  final DateTime? ts;
  final num avg;
  final num min;
  final num max;
  Point.fromJson(Json j)
      : ts = date(j['ts']),
        avg = n(j['avg']),
        min = n(j['min']),
        max = n(j['max']);
}

class Series {
  final String deviceId;
  final String metric;
  final String range;
  final String resolution;
  final String unit;
  final List<Point> points;
  Series.fromJson(Json j)
      : deviceId = str(j['device_id']),
        metric = str(j['metric']),
        range = str(j['range']),
        resolution = str(j['resolution']),
        unit = str(j['unit']),
        points = rows(j['points'], Point.fromJson);
}
