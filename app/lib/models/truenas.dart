import 'json.dart';

class Pool {
  final String name;
  final String status;
  final bool healthy;
  final num usedBytes;
  final num totalBytes;
  final num usedPct;
  Pool.fromJson(Json j)
      : name = str(j['name']),
        status = str(j['status']),
        healthy = flag(j['healthy']),
        usedBytes = n(j['used_bytes']),
        totalBytes = n(j['total_bytes']),
        usedPct = n(j['used_pct']);
}

class Disk {
  final String name;
  final String model;
  final String serial;
  final num sizeBytes;
  final num tempC;
  final String smartStatus;
  Disk.fromJson(Json j)
      : name = str(j['name']),
        model = str(j['model']),
        serial = str(j['serial']),
        sizeBytes = n(j['size_bytes']),
        tempC = n(j['temp_c']),
        smartStatus = str(j['smart_status']);
}

class NasAlert {
  final String uuid;
  final String level;
  final String formatted;
  final String datetime;
  final bool dismissed;
  NasAlert.fromJson(Json j)
      : uuid = str(j['uuid']),
        level = str(j['level']),
        formatted = str(j['formatted']),
        datetime = str(j['datetime']),
        dismissed = flag(j['dismissed']);
}

class Nas {
  final String hostname;
  final String version;
  final num uptimeSec;
  final num cpuPct;
  final num memUsed;
  final num memTotal;
  final List<Pool> pools;
  final List<Disk> disks;
  final List<NasAlert> alerts;
  Nas.fromJson(Json j)
      : hostname = str(j['hostname']),
        version = str(j['version']),
        uptimeSec = n(j['uptime_sec']),
        cpuPct = n(j['cpu_pct']),
        memUsed = n(j['mem_used']),
        memTotal = n(j['mem_total']),
        pools = rows(j['pools'], Pool.fromJson),
        disks = rows(j['disks'], Disk.fromJson),
        alerts = rows(j['alerts'], NasAlert.fromJson);
}
