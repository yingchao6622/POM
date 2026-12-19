import '../widgets/ui.dart';
import '../widgets/chart.dart';

class OverviewPage extends StatelessWidget {
  const OverviewPage({super.key});
  @override
  Widget build(BuildContext context) {
    final s = session(context), go = scope(context).go;
    return ListenableBuilder(
        listenable: s,
        builder: (c, _) {
          final data = s.overview;
          if (data == null)
            return empty(s.error == null ? '正在连接 POM…' : '请在设置中检查后端地址和 Token');
          final devices = data.devices;
          final count = devices.where((d) => d.online).length;
          final summary = data.summary;
          final ratio = devices.isEmpty ? 0.0 : count / devices.length;
          return stack([
            panel('设备在线率', [
              Row(children: [
                SizedBox.square(
                    dimension: 74,
                    child: Stack(alignment: Alignment.center, children: [
                      SizedBox.expand(
                          child: CircularProgressIndicator(
                              value: ratio,
                              color: green,
                              strokeWidth: 7,
                              backgroundColor: green.withOpacity(.13),
                              strokeCap: StrokeCap.round)),
                      Text('${(ratio * 100).round()}%',
                          style: const TextStyle(fontWeight: FontWeight.bold))
                    ])),
                const SizedBox(width: 24),
                Expanded(
                    child: line([
                  stat('在线 / 总数', '$count / ${devices.length}'),
                  stat('告警', '${summary.alerts}',
                      summary.alerts > 0 ? gold : green)
                ]))
              ]),
              line([
                pill('节点 ${summary.pveNodes}', blue),
                pill('VM ${summary.vms}', blue),
                pill('LXC ${summary.lxc}', blue),
                if (devices.any((d) => d.type == 'truenas'))
                  pill(summary.truenasHealthy ? 'ZFS 健康' : 'ZFS 异常',
                      summary.truenasHealthy ? green : red)
              ])
            ]),
            for (final d in devices.where((d) => d.type == 'openclash'))
              Fetch(
                  () => s.api.clash(d.id),
                  (v, _) => panel(d.name, [live(context, d.id, v)],
                      action: ActionChip(
                          label: Text(v.mode), onPressed: () => go(1, d.id))),
                  key: ValueKey(d.id),
                  seconds: s.config.seconds),
            grid([
              for (final d in devices)
                if (d.type == 'pve')
                  Fetch(
                      () => s.api.cluster(d.id),
                      (v, _) => panel(d.name, [
                            line([
                              pill('${v.nodes.length} 节点'),
                              pill('${v.resources.length} VM / LXC', blue)
                            ]),
                            for (final n in v.nodes)
                              meter('${n.name} · CPU', n.cpuPct)
                          ]),
                      key: ValueKey(d.id),
                      seconds: s.config.seconds)
                else if (d.type == 'truenas')
                  Fetch(
                      () => s.api.nas(d.id),
                      (v, _) => panel(d.name, [
                            for (final p in v.pools)
                              line([
                                pill(p.name, p.healthy ? green : red),
                                Text('${p.status} · ${fixed(p.usedPct)}%')
                              ])
                          ]),
                      key: ValueKey(d.id),
                      seconds: s.config.seconds)
            ]),
            panel('最近告警', [
              Fetch(() => s.api.alerts(3), (v, _) => alertList(v),
                  seconds: s.config.seconds)
            ]),
            Text('全部设备', style: Theme.of(c).textTheme.titleMedium),
            grid([
              for (final d in devices)
                deviceCard(
                    d,
                    () => go(
                        const {
                              'openclash': 1,
                              'pve': 2,
                              'truenas': 3,
                              'mikrotik': 4,
                              'openwrt': 4
                            }[d.type] ??
                            5,
                        d.id))
            ])
          ]);
        });
  }
}
