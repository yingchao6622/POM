import '../widgets/ui.dart';
import '../widgets/chart.dart';

class NetworkPage extends StatefulWidget {
  final String? initial;
  final bool wrt;
  const NetworkPage(this.initial, this.wrt, {super.key});
  @override
  State<NetworkPage> createState() => _NetworkState();
}

class _NetworkState extends State<NetworkPage> {
  late bool wrt = widget.wrt;
  @override
  Widget build(BuildContext context) {
    final s = session(context);
    Widget ports(List<Port> list, [void Function(Port, bool)? toggle]) =>
        panel('网络接口', [
          for (final p in list)
            stack([
              Row(children: [
                Expanded(child: Text('${p.name}  ${p.type}')),
                pill(
                    p.disabled
                        ? '禁用'
                        : p.running
                            ? '运行'
                            : '断开',
                    p.running && !p.disabled ? green : red),
                if (toggle != null)
                  Switch(value: !p.disabled, onChanged: (on) => toggle(p, !on))
              ]),
              line([
                pill('↓ ${rate(p.rxBps)}', blue),
                pill('↑ ${rate(p.txBps)}'),
                Text('掉线 ${p.linkDowns} 次')
              ])
            ])
        ]);
    return stack([
      choose(wrt ? 'w' : 'm', const {'m': 'MikroTik · v7', 'w': 'OpenWrt'},
          (v) => setState(() => wrt = v == 'w')),
      Devices(
          {wrt ? 'openwrt' : 'mikrotik'},
          (d) => wrt
              ? Fetch(
                  () => s.api.wrt(d.id),
                  (v, _) => stack([
                        panel(v.hostname, [
                          Text('${v.model} · ${v.release}'),
                          Text('运行 ${duration(v.uptimeSec)} · ${v.tempC} °C'),
                          Text('负载  1 / 5 / 15 分钟    ${v.load.join("  ")}'),
                          meter('内存', v.memUsed, v.memTotal)
                        ]),
                        ports(v.interfaces),
                        History(d.id, const [
                          'load_1m',
                          'mem_pct',
                          'temp_c',
                          'net_rx_bps',
                          'net_tx_bps'
                        ])
                      ]),
                  seconds: s.config.seconds)
              : Fetch(
                  () => s.api.router(d.id),
                  (v, reload) => stack([
                        panel(v.identity, [
                          Text('${v.boardName} · ${v.version}'),
                          Text('运行 ${v.uptime} · ${v.tempC} °C'),
                          meter('CPU', v.cpuLoad),
                          meter('内存', v.memUsed, v.memTotal)
                        ]),
                        ports(
                            v.interfaces,
                            (p, disabled) => run(context,
                                () => s.api.toggle(d.id, p.name, disabled),
                                confirm: disabled
                                    ? '禁用 ${p.name} 可能导致管理连接中断，继续吗？'
                                    : null,
                                reload: reload)),
                        History(d.id, [
                          'cpu_pct',
                          'mem_pct',
                          'temp_c',
                          for (final p in v.interfaces)
                            for (final m in ['rx_bps', 'tx_bps'])
                              'mikrotik.iface.${p.name}.$m'
                        ]),
                        panel('DHCP 租约', [
                          if (v.dhcpLeases.isEmpty) empty(),
                          for (final l in v.dhcpLeases)
                            ListTile(
                                contentPadding: EdgeInsets.zero,
                                title: Text('${l.address}   ${l.hostName}'),
                                subtitle: Text('${l.macAddress} · ${l.status}'))
                        ])
                      ]),
                  seconds: s.config.seconds),
          initial: widget.initial)
    ]);
  }
}
