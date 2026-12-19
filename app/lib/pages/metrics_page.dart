import '../widgets/ui.dart';
import '../widgets/chart.dart';

class MetricsPage extends StatefulWidget {
  const MetricsPage({super.key});
  @override
  State<MetricsPage> createState() => _MetricsState();
}

class _MetricsState extends State<MetricsPage> {
  final cache = <String, Future<List<String>>>{};
  @override
  Widget build(BuildContext context) {
    final api = session(context).api;
    return Devices(const {'pve', 'truenas', 'mikrotik', 'openwrt', 'openclash'},
        (d) {
      Future<List<String>> discover() async {
        switch (d.type) {
          case 'pve':
            return [
              for (final node in (await api.cluster(d.id)).nodes)
                for (final m in ['cpu_pct', 'mem_pct'])
                  'pve.node.${node.name}.$m'
            ];
          case 'truenas':
            return [
              for (final p in (await api.nas(d.id)).pools)
                'truenas.pool.${p.name}.used_pct'
            ];
          case 'mikrotik':
            return [
              for (final p in (await api.router(d.id)).interfaces)
                for (final m in ['rx_bps', 'tx_bps'])
                  'mikrotik.iface.${p.name}.$m'
            ];
          case 'openclash':
            return [
              'openclash.up_bps',
              'openclash.down_bps',
              'openclash.connections'
            ];
          default:
            return [];
        }
      }

      return FutureBuilder<List<String>>(
          future: cache.putIfAbsent(d.id, discover),
          builder: (c, s) => stack([
                if (s.hasError) Text('专属指标加载失败 · ${s.error}'),
                History(d.id, [
                  ...?s.data,
                  'cpu_pct',
                  'disk_pct',
                  'mem_pct',
                  'mem_used_bytes',
                  'mem_total_bytes',
                  'load_1m',
                  'uptime_sec',
                  'temp_c',
                  'net_rx_bps',
                  'net_tx_bps'
                ])
              ]));
    });
  }
}
