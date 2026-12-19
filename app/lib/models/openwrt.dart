import 'json.dart';
import 'mikrotik.dart';

class Wrt {
  final String hostname;
  final String model;
  final String release;
  final num uptimeSec;
  final List<num> load;
  final num memUsed;
  final num memTotal;
  final num tempC;
  final List<Port> interfaces;
  Wrt.fromJson(Json j)
      : hostname = str(j['hostname']),
        model = str(j['model']),
        release = str(j['release']),
        uptimeSec = n(j['uptime_sec']),
        load = array(j['load']).map(n).toList(),
        memUsed = n(j['mem_used']),
        memTotal = n(j['mem_total']),
        tempC = n(j['temp_c']),
        interfaces = rows(j['interfaces'], Port.fromJson);
}
