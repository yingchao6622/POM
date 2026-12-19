import 'json.dart';

class Clash {
  final String version;
  final String mode;
  final bool allowLan;
  final String logLevel;
  final bool ipv6;
  final bool tunEnabled;
  final num memoryBytes;
  final num upBps;
  final num downBps;
  final num connectionsCount;
  final num uploadTotal;
  final num downloadTotal;
  Clash.fromJson(Json j)
      : version = str(j['version']),
        mode = str(j['mode']),
        allowLan = flag(j['allow_lan']),
        logLevel = str(j['log_level']),
        ipv6 = flag(j['ipv6']),
        tunEnabled = flag(j['tun_enabled']),
        memoryBytes = n(j['memory_bytes']),
        upBps = n(j['up_bps']),
        downBps = n(j['down_bps']),
        connectionsCount = n(j['connections_count']),
        uploadTotal = n(j['upload_total']),
        downloadTotal = n(j['download_total']);
}

class Delay {
  final num delay;
  Delay.fromJson(Json j) : delay = n(j['delay']);
}

class Proxy {
  final String name;
  final String type;
  final String now;
  final List<String> all;
  final List<Delay> history;
  Proxy.fromJson(Json j)
      : name = str(j['name']),
        type = str(j['type']),
        now = str(j['now']),
        all = array(j['all']).map(str).toList(),
        history = rows(j['history'], Delay.fromJson);
}

class Metadata {
  final String host;
  final String destinationIP;
  final String destinationPort;
  final String sourceIP;
  final String network;
  final String process;
  Metadata.fromJson(Json j)
      : host = str(j['host']),
        destinationIP = str(j['destinationIP'] ?? j['destination_ip']),
        destinationPort = str(j['destinationPort'] ?? j['destination_port']),
        sourceIP = str(j['sourceIP'] ?? j['source_ip']),
        network = str(j['network']),
        process = str(j['process']);
}

class Connection {
  final String id;
  final Metadata metadata;
  final num upload;
  final num download;
  final List<String> chains;
  final String rule;
  final String start;
  Connection.fromJson(Json j)
      : id = str(j['id']),
        metadata = Metadata.fromJson(obj(j['metadata'])),
        upload = n(j['upload']),
        download = n(j['download']),
        chains = array(j['chains']).map(str).toList(),
        rule = str(j['rule']),
        start = str(j['start']);
}

class Connections {
  final num uploadTotal;
  final num downloadTotal;
  final List<Connection> connections;
  Connections.fromJson(Json j)
      : uploadTotal = n(j['uploadTotal'] ?? j['upload_total']),
        downloadTotal = n(j['downloadTotal'] ?? j['download_total']),
        connections = rows(j['connections'], Connection.fromJson);
}

class Rule {
  final String type;
  final String payload;
  final String proxy;
  final num size;
  Rule.fromJson(Json j)
      : type = str(j['type']),
        payload = str(j['payload']),
        proxy = str(j['proxy']),
        size = n(j['size']);
}

class Provider {
  final String name;
  final String type;
  final String vehicleType;
  final String updatedAt;
  Provider.fromJson(Json j)
      : name = str(j['name']),
        type = str(j['type']),
        vehicleType = str(j['vehicleType'] ?? j['vehicle_type']),
        updatedAt = str(j['updatedAt'] ?? j['updated_at']);
}

class LogEntry {
  final String type;
  final String payload;
  LogEntry.fromJson(Json j)
      : type = str(j['type']),
        payload = str(j['payload']);
}

class Traffic {
  final num upBps;
  final num downBps;
  Traffic.fromJson(Json j)
      : upBps = n(j['up_bps'] ?? j['up'] ?? j['tx_bps']),
        downBps = n(j['down_bps'] ?? j['down'] ?? j['rx_bps']);
}
