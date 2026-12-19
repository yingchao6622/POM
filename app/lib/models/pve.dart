import 'json.dart';

class Node {
  final String name;
  final String status;
  final num cpuPct;
  final num memUsed;
  final num memTotal;
  final num diskUsed;
  final num diskTotal;
  final num uptime;
  final List<num> loadAvg;
  Node.fromJson(Json j)
      : name = str(j['name']),
        status = str(j['status']),
        cpuPct = n(j['cpu_pct']),
        memUsed = n(j['mem_used']),
        memTotal = n(j['mem_total']),
        diskUsed = n(j['disk_used']),
        diskTotal = n(j['disk_total']),
        uptime = n(j['uptime']),
        loadAvg = array(j['load_avg']).map(n).toList();
}

class Guest {
  final String vmid;
  final String name;
  final String type;
  final String node;
  final String status;
  final num cpuPct;
  final num memUsed;
  final num memTotal;
  final num netIn;
  final num netOut;
  final num diskRead;
  final num diskWrite;
  final num uptime;
  Guest.fromJson(Json j)
      : vmid = str(j['vmid']),
        name = str(j['name']),
        type = str(j['type']),
        node = str(j['node']),
        status = str(j['status']),
        cpuPct = n(j['cpu_pct']),
        memUsed = n(j['mem_used']),
        memTotal = n(j['mem_total']),
        netIn = n(j['net_in']),
        netOut = n(j['net_out']),
        diskRead = n(j['disk_read']),
        diskWrite = n(j['disk_write']),
        uptime = n(j['uptime']);
}

class Storage {
  final String name;
  final String node;
  final String type;
  final num used;
  final num total;
  Storage.fromJson(Json j)
      : name = str(j['name'] ?? j['storage']),
        node = str(j['node']),
        type = str(j['type']),
        used = n(j['used']),
        total = n(j['total']);
}

class Cluster {
  final List<Node> nodes;
  final List<Guest> resources;
  final List<Storage> storages;
  Cluster.fromJson(Json j)
      : nodes = rows(j['nodes'], Node.fromJson),
        resources = rows(j['resources'], Guest.fromJson),
        storages = rows(j['storages'], Storage.fromJson);
}
