import '../widgets/ui.dart';
import '../widgets/chart.dart';

class TruenasPage extends StatelessWidget {
  final String? initial;
  const TruenasPage(this.initial, {super.key});
  @override
  Widget build(BuildContext context) {
    final s = session(context);
    return Devices(
        const {'truenas'},
        (d) => Fetch(
            () => s.api.nas(d.id),
            (v, reload) => stack([
                  panel(v.hostname, [
                    Text('${v.version} · 运行 ${duration(v.uptimeSec)}'),
                    meter('CPU', v.cpuPct),
                    meter('内存', v.memUsed, v.memTotal)
                  ]),
                  grid([
                    for (final p in v.pools)
                      panel('ZFS  /  ${p.name}',
                          [meter('已用', p.usedBytes, p.totalBytes)],
                          action: pill(p.status, p.healthy ? green : red))
                  ]),
                  if (v.pools.isNotEmpty)
                    History(d.id, [
                      for (final p in v.pools) 'truenas.pool.${p.name}.used_pct'
                    ]),
                  panel('物理磁盘', [
                    for (final disk in v.disks)
                      stack([
                        Text(
                            '${disk.name}  ·  ${disk.model}  ·  ${bytes(disk.sizeBytes)}'),
                        line([
                          pill('${disk.tempC} °C',
                              disk.tempC >= 55 ? red : green),
                          pill(
                              'SMART  ${disk.smartStatus}',
                              const ['PASSED', 'OK', 'PASS']
                                      .contains(disk.smartStatus.toUpperCase())
                                  ? green
                                  : gold)
                        ])
                      ])
                  ]),
                  panel('系统告警', [
                    if (v.alerts.isEmpty) empty('暂无告警'),
                    for (final a in v.alerts)
                      ListTile(
                          contentPadding: EdgeInsets.zero,
                          title: Text(a.formatted),
                          subtitle: Text('${a.level} · ${a.datetime}'),
                          trailing: a.dismissed
                              ? pill('已忽略', blue)
                              : TextButton(
                                  onPressed: () => run(context,
                                      () => s.api.dismiss(d.id, a.uuid),
                                      reload: reload),
                                  child: const Text('忽略')))
                  ])
                ]),
            seconds: s.config.seconds),
        initial: initial);
  }
}
