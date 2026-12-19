import '../widgets/ui.dart';
import '../widgets/chart.dart';

class OpenclashPage extends StatelessWidget {
  final String? initial;
  const OpenclashPage(this.initial, {super.key});
  @override
  Widget build(BuildContext context) =>
      Devices(const {'openclash'}, (d) => _Console(d.id), initial: initial);
}

class _Console extends StatefulWidget {
  final String id;
  const _Console(this.id);
  @override
  State<_Console> createState() => _ConsoleState();
}

class _ConsoleState extends State<_Console> {
  String tab = 'groups', query = '', group = '';
  int limit = 40;
  final delays = <String, num>{};
  String get id => widget.id;
  Session get s => session(context);
  bool matches(String text) => text.toLowerCase().contains(query);
  Widget filter(String hint) => search(
      hint,
      (v) => setState(() {
            query = v.toLowerCase();
            limit = 40;
          }));
  Widget results(Iterable<Widget> items) => stack([
        if (items.isEmpty) empty('没有匹配项'),
        ...items.take(limit),
        if (items.length > limit)
          TextButton(
              onPressed: () => setState(() => limit += 40),
              child: Text('继续加载 · 共 ${items.length} 条'))
      ]);

  @override
  Widget build(BuildContext context) {
    final api = s.api;
    return Fetch(() => api.clash(id), (v, reload) {
      void patch(Json data) =>
          run(context, () => api.patch(id, data), reload: reload);
      return stack([
        panel(
            'Mihomo  ·  ${v.version}',
            [
              live(context, id, v),
              line([
                pill('${v.connectionsCount} 连接'),
                pill('内存 ${bytes(v.memoryBytes)}', blue)
              ]),
              choose(
                  v.mode.toLowerCase(),
                  const {
                    'rule': 'Rule',
                    'global': 'Global',
                    'direct': 'Direct'
                  },
                  (mode) => patch({'mode': mode}))
            ],
            action: pill(v.mode, blue)),
        choose(
            tab,
            const {
              'groups': '策略组',
              'nodes': '节点',
              'connections': '连接',
              'rules': '规则',
              'providers': '订阅',
              'config': '配置',
              'logs': '日志'
            },
            (k) => setState(() {
                  tab = k;
                  query = '';
                  limit = 40;
                })),
        KeyedSubtree(
            key: ValueKey(tab),
            child: switch (tab) {
              'groups' || 'nodes' => Fetch(() => api.proxies(id), proxies),
              'connections' => Fetch(() => api.connections(id), connections,
                  seconds: s.config.seconds),
              'rules' => Fetch(
                  () => api.rules(id),
                  (rules, _) => panel('分流规则 · ${rules.length}', [
                        filter('类型、内容或策略'),
                        results(rules
                            .where((r) =>
                                matches('${r.payload} ${r.type} ${r.proxy}'))
                            .map((r) => ListTile(
                                contentPadding: EdgeInsets.zero,
                                title: Text(
                                    r.payload.isEmpty ? r.type : r.payload),
                                subtitle: Text('${r.type} → ${r.proxy}'))))
                      ])),
              'providers' => stack([
                  for (final kind in ['proxies', 'rules'])
                    Fetch(
                        () => api.providers(id, kind),
                        (list, refresh) =>
                            panel(kind == 'proxies' ? '代理订阅' : '规则订阅', [
                              if (list.isEmpty) empty(),
                              for (final p in list)
                                ListTile(
                                    contentPadding: EdgeInsets.zero,
                                    title: Text(p.name),
                                    subtitle: Text(
                                        '${p.type} ${p.vehicleType}  ${p.updatedAt}'),
                                    trailing: IconButton(
                                        tooltip: '更新',
                                        onPressed: () => run(context,
                                            () => api.update(id, kind, p.name),
                                            reload: refresh),
                                        icon: const Icon(Icons.sync)))
                            ]))
                ]),
              'config' => panel('运行配置', [
                  for (final e in {
                    'allow-lan': v.allowLan,
                    'ipv6': v.ipv6,
                    'tun': v.tunEnabled
                  }.entries)
                    SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(e.key),
                        value: e.value,
                        onChanged: (on) => patch({
                              e.key: e.key == 'tun' ? {'enable': on} : on
                            })),
                  menu(
                      '日志等级',
                      v.logLevel,
                      [
                        v.logLevel,
                        'silent',
                        'error',
                        'warning',
                        'info',
                        'debug'
                      ],
                      (value) => patch({'log-level': value})),
                  line([
                    for (final op in const {
                      'reload': '重载配置',
                      'flush-fakeip': '清空 FakeIP',
                      'flush-dns': '清空 DNS'
                    }.entries)
                      OutlinedButton(
                          onPressed: () => run(
                              context, () => api.maintain(id, op.key),
                              confirm: '确定${op.value}？', reload: reload),
                          child: Text(op.value))
                  ])
                ]),
              _ => ValueListenableBuilder(
                  valueListenable: s.journal(id),
                  builder: (c, list, _) => panel(
                      '实时日志 · ${list.length}',
                      [
                        filter('等级或内容'),
                        results(list
                            .where((l) => matches('${l.type} ${l.payload}'))
                            .map((l) => SelectableText(
                                '[${l.type}]  ${l.payload}',
                                style: const TextStyle(
                                    fontFamily: 'monospace', fontSize: 12))))
                      ],
                      action: IconButton(
                          tooltip: '清空本地日志',
                          onPressed: () => s.journal(id).value = [],
                          icon: const Icon(Icons.clear_all))))
            })
      ]);
    }, seconds: s.config.seconds);
  }

  Widget proxies(Map<String, Proxy> map, VoidCallback reload) {
    final api = s.api;
    final groups = map.values.where((p) => p.all.isNotEmpty);
    final selected = tab == 'nodes' || groups.isEmpty
        ? null
        : groups.firstWhere((p) => p.name == group, orElse: () => groups.first);
    final names = (selected?.all ??
            map.values.where((p) => p.all.isEmpty).map((p) => p.name).toList())
        .where(matches);
    void test(String name, {bool all = false}) => run(context, () async {
          final result = await api.delay(id, name, group: all);
          if (mounted) setState(() => delays.addAll(result));
        });
    Widget tile(String name) {
      final p = map[name];
      final delay = delays[name] ?? p?.history.lastOrNull?.delay;
      final active = selected?.now == name;
      return Card(
          elevation: 0,
          color: active ? Theme.of(context).colorScheme.primaryContainer : null,
          child: ListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: 10),
              title: Text(name, maxLines: 2, overflow: TextOverflow.ellipsis),
              subtitle: line([
                Text(p?.type ?? ''),
                if (delay != null)
                  pill(delay <= 0 ? '超时' : '$delay ms', latency(delay))
              ]),
              trailing: IconButton(
                  tooltip: '单节点测速',
                  onPressed: () => test(name),
                  icon: const Icon(Icons.speed)),
              onTap: selected == null || active
                  ? null
                  : () => run(
                      context, () => api.select(id, selected.name, name),
                      reload: reload)));
    }

    return stack([
      if (selected != null)
        panel('策略选择', [
          menu(
              '策略组',
              selected.name,
              groups.map((p) => p.name),
              (v) => setState(() {
                    group = v;
                    limit = 40;
                  })),
          line([
            pill(selected.type),
            Text('当前 · ${selected.now}'),
            TextButton.icon(
                onPressed: () => test(selected.name, all: true),
                icon: const Icon(Icons.bolt),
                label: const Text('整组测速'))
          ])
        ]),
      filter('搜索节点'),
      if (names.isEmpty) empty(),
      grid(names.take(limit).map(tile).toList(), width: 220),
      if (names.length > limit)
        TextButton(
            onPressed: () => setState(() => limit += 40),
            child: const Text('更多节点'))
    ]);
  }

  Widget connections(Connections v, VoidCallback reload) {
    final api = s.api;
    return panel('活跃连接 · ${v.connections.length}', [
      line([
        pill('↓ ${bytes(v.downloadTotal)}', blue),
        pill('↑ ${bytes(v.uploadTotal)}'),
        TextButton(
            onPressed: () => run(context, () => api.disconnect(id),
                confirm: '断开所有活跃连接？', reload: reload),
            child: const Text('全部断开'))
      ]),
      filter('域名、IP、进程或代理'),
      results(v.connections
          .where((x) => matches(
              '${x.metadata.host} ${x.metadata.destinationIP} ${x.metadata.sourceIP} ${x.metadata.process} ${x.chains.join(" ")}'))
          .map((x) {
        final m = x.metadata;
        return ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(
                '${m.host.isEmpty ? m.destinationIP : m.host}:${m.destinationPort}'),
            subtitle: Text(
                '${m.network}  ${m.sourceIP} · ${x.chains.join(" → ")}\n↓ ${bytes(x.download)}  ↑ ${bytes(x.upload)}'),
            trailing: IconButton(
                tooltip: '断开',
                icon: const Icon(Icons.close),
                onPressed: () => run(context, () => api.disconnect(id, x.id),
                    reload: reload)));
      }))
    ]);
  }
}
