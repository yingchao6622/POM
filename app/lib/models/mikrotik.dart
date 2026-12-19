import 'json.dart';

class Port {
  final String name;
  final String type;
  final bool running;
  final bool disabled;
  final num rxBps;
  final num txBps;
  final num rxBytes;
  final num txBytes;
  final num linkDowns;
  Port.fromJson(Json j)
      : name = str(j['name'] ?? j['device']),
        type = str(j['type']),
        running = flag(j['running'] ?? j['up']),
        disabled = flag(j['disabled']),
        rxBps = n(j['rx_bps']),
        txBps = n(j['tx_bps']),
        rxBytes = n(j['rx_bytes']),
        txBytes = n(j['tx_bytes']),
        linkDowns = n(j['link_downs']);
}

class Lease {
  final String address;
  final String macAddress;
  final String hostName;
  final String status;
  Lease.fromJson(Json j)
      : address = str(j['address'] ?? j['ip']),
        macAddress = str(j['mac_address'] ?? j['mac'] ?? j['mac-address']),
        hostName = str(j['host_name'] ?? j['hostname'] ?? j['host-name']),
        status = str(j['status']);
}

class Router {
  final String identity;
  final String boardName;
  final String version;
  final String uptime;
  final num cpuLoad;
  final num memUsed;
  final num memTotal;
  final num tempC;
  final List<Port> interfaces;
  final List<Lease> dhcpLeases;
  Router.fromJson(Json j)
      : identity = str(j['identity']),
        boardName = str(j['board_name']),
        version = str(j['version']),
        uptime = str(j['uptime']),
        cpuLoad = n(j['cpu_load']),
        memUsed = n(j['mem_used']),
        memTotal = n(j['mem_total']),
        tempC = n(j['temp_c']),
        interfaces = rows(j['interfaces'], Port.fromJson),
        dhcpLeases = rows(j['dhcp_leases'], Lease.fromJson);
}
