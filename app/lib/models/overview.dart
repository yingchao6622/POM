import 'json.dart';
import 'devices.dart';
import 'openclash.dart';

class Summary {
  final num online;
  final num total;
  final num pveNodes;
  final num vms;
  final num lxc;
  final num alerts;
  final bool truenasHealthy;
  final Clash openclash;
  Summary.fromJson(Json j)
      : online = n(j['devices_online'] ?? j['online'] ?? j['online_devices']),
        total = n(j['devices_total'] ?? j['total'] ?? j['total_devices']),
        pveNodes = n(j['nodes_total'] ?? j['pve_nodes'] ?? j['nodes']),
        vms = n(j['vm_total'] ?? j['vms'] ?? j['vm_count']),
        lxc = n(j['lxc_total'] ?? j['lxc'] ?? j['lxcs']),
        alerts = n(j['alerts_count'] ?? j['alerts'] ?? j['alert_count']),
        truenasHealthy = flag(j['truenas_healthy']),
        openclash = Clash.fromJson({
          'mode': j['openclash_mode'],
          'up_bps': j['openclash_up_bps'],
          'down_bps': j['openclash_down_bps'],
          ...obj(j['openclash'])
        });
}

class Overview {
  final Summary summary;
  final List<Device> devices;
  Overview.fromJson(Json j)
      : summary = Summary.fromJson(obj(j['summary'])),
        devices = rows(j['devices'], Device.fromJson);
}
