import '../widgets/ui.dart';
import '../widgets/chart.dart';

class PvePage extends StatelessWidget {
  final String? initial;
  const PvePage(this.initial, {super.key});
  @override
  Widget build(BuildContext context) {
    final s = session(context);
    return Devices(
        const {'pve'},
        (d) => Fetch(() => s.api.cluster(d.id),
            (v, reload) => _ClusterView(d.id, v, reload),
            seconds: s.config.seconds),
        initial: initial);
  }
}

class _ClusterView extends StatefulWidget {
  final String id;
  final Cluster data;
  final VoidCallback reload;
  const _ClusterView(this.id, this.data, this.reload);
  @override
  State<_ClusterView> createState() => _ClusterState();
}

class _ClusterState extends State<_ClusterView> {
  String node = '', type = '', query = '';
  @override
  Widget build(BuildContext context) {
    final api = session(context).api;
    final v = widget.data;
    final guests = v.resources.where((g) =>
        (node.isEmpty || node == g.node) &&
        (type.isEmpty || type == g.type) &&
        '${g.vmid} ${g.name} ${g.status}'.toLowerCase().contains(query));
    return stack([
      panel('集群资源', [
        line([
          pill('节点 ${v.nodes.length}'),
          pill('VM ${v.resources.where((g) => g.type == "qemu").length}', blue),
          pill('LXC ${v.resources.where((g) => g.type == "lxc").length}', gold)
        ]),
        choose(node, {'': '全部', for (final n in v.nodes) n.name: n.name},
            (k) => setState(() => node = k))
      ]),
      grid([
        for (final n in v.nodes)
          if (node == '' || node == n.name)
            panel(
                n.name,
                [
                  Text(
                      '运行 ${duration(n.uptime)} · 负载 ${n.loadAvg.join(" / ")}'),
                  meter('CPU', n.cpuPct),
                  meter('内存', n.memUsed, n.memTotal),
                  meter('存储', n.diskUsed, n.diskTotal)
                ],
                action: pill(n.status, n.status == 'online' ? green : red))
      ]),
      if (v.nodes.isNotEmpty)
        History(
            widget.id,
            [
              for (final n in v.nodes)
                if (node == '' || node == n.name)
                  for (final m in ['cpu_pct', 'mem_pct'])
                    'pve.node.${n.name}.$m'
            ]..add('cpu_pct')),
      panel('虚拟机与容器', [
        search('名称、ID 或运行状态', (k) => setState(() => query = k.toLowerCase())),
        choose(type, const {'': '全部', 'qemu': 'VM', 'lxc': 'LXC'},
            (k) => setState(() => type = k)),
        if (guests.isEmpty) empty(),
        for (final g in guests)
          ExpansionTile(
              key: ValueKey((g.node, g.type, g.vmid)),
              tilePadding: EdgeInsets.zero,
              title: Text('${g.vmid}  ${g.name}'),
              subtitle: Text('${g.node} · ${g.type} · ${g.status}'),
              children: [
                meter('CPU', g.cpuPct),
                meter('内存', g.memUsed, g.memTotal),
                line([
                  for (final a in const {
                    'start': '启动',
                    'stop': '强制停止',
                    'shutdown': '关机',
                    'reboot': '重启',
                    'suspend': '挂起',
                    'resume': '恢复'
                  }.entries)
                    OutlinedButton(
                        onPressed: () => run(
                            context, () => api.action(widget.id, g, a.key),
                            confirm:
                                '确定${a.value} ${g.node} / ${g.name} (#${g.vmid})？${a.key == "stop" ? " 未保存的数据可能丢失。" : ""}',
                            reload: widget.reload),
                        child: Text(a.value))
                ])
              ])
      ])
    ]);
  }
}
