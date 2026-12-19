import 'widgets/ui.dart';
import 'core/config.dart';
import 'pages/overview_page.dart';
import 'pages/pve_page.dart';
import 'pages/truenas_page.dart';
import 'pages/network_page.dart';
import 'pages/metrics_page.dart';
import 'pages/settings_page.dart';
import 'pages/openclash_page.dart';

class PomApp extends StatefulWidget {
  final ConfigStore store;
  final Config config;
  const PomApp(this.store, this.config, {super.key});
  @override
  State<PomApp> createState() => _PomAppState();
}

class _PomAppState extends State<PomApp> {
  late Session s = Session(widget.config);
  int index = 0;
  String? id;
  bool wrt = false;
  static const titles = ['总览', 'OpenClash', 'PVE', 'TrueNAS', '网络', '历史', '设置'];
  static const icons = [
    Icons.dashboard_rounded,
    Icons.hub_outlined,
    Icons.dns_outlined,
    Icons.storage_rounded,
    Icons.router_outlined,
    Icons.insights,
    Icons.settings_outlined
  ];
  void go(int i, String? target) => setState(() {
        index = i;
        id = target;
        wrt = target != null &&
            (s.overview?.devices
                    .any((d) => d.id == target && d.type == 'openwrt') ??
                false);
      });
  Future<void> apply(Config config) async {
    await widget.store.save(config);
    if (!mounted) return;
    final old = s;
    setState(() {
      s = Session(config);
      id = null;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      old.dispose();
    });
  }

  @override
  void dispose() {
    s.dispose();
    super.dispose();
  }

  ThemeData theme(Brightness b) {
    final colors =
        ColorScheme.fromSeed(seedColor: const Color(0xff3566da), brightness: b);
    return ThemeData(
        useMaterial3: true,
        colorScheme: colors,
        scaffoldBackgroundColor: b == Brightness.light
            ? const Color(0xfff1f4fa)
            : const Color(0xff0c111c),
        cardColor: colors.surface,
        inputDecorationTheme: InputDecorationTheme(
            filled: true,
            fillColor: colors.surfaceContainerHighest.withOpacity(.45),
            border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: BorderSide.none)));
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'POM',
      theme: theme(Brightness.light),
      darkTheme: theme(Brightness.dark),
      themeMode: s.config.theme,
      home: Scope(s, go, revision, child: LayoutBuilder(builder: (c, b) {
        final wide = b.maxWidth >= 760 && b.maxHeight >= 570;
        const mobile = [0, 1, 2, 5, 6];
        final infra = index >= 2 && index <= 4;
        final page = switch (index) {
          0 => const OverviewPage(),
          1 => OpenclashPage(id),
          2 => PvePage(id),
          3 => TruenasPage(id),
          4 => NetworkPage(id, wrt),
          5 => const MetricsPage(),
          _ => SettingsPage(s.config, apply)
        };
        return Scaffold(
            bottomNavigationBar: wide
                ? null
                : NavigationBar(
                    height: 68,
                    selectedIndex: mobile.indexOf(infra ? 2 : index),
                    onDestinationSelected: (i) => go(mobile[i], null),
                    destinations: [
                        for (final i in mobile)
                          NavigationDestination(
                              icon: Icon(icons[i]),
                              label: i == 2
                                  ? '设备'
                                  : i == 1
                                      ? '代理'
                                      : titles[i])
                      ]),
            body: SafeArea(
                child: Row(children: [
              if (wide)
                NavigationRail(
                    extended: b.maxWidth >= 1050,
                    minExtendedWidth: 184,
                    leading: const Padding(
                        padding: EdgeInsets.all(16),
                        child: Text('P O M',
                            style: TextStyle(
                                fontWeight: FontWeight.w900, fontSize: 22))),
                    selectedIndex: index,
                    onDestinationSelected: (i) => go(i, null),
                    destinations: [
                      for (int i = 0; i < titles.length; i++)
                        NavigationRailDestination(
                            icon: Icon(icons[i]), label: Text(titles[i]))
                    ]),
              Expanded(
                  child: Center(
                      child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 1160),
                          child: Padding(
                              padding: EdgeInsets.symmetric(
                                  horizontal: wide ? 28 : 14),
                              child: Column(children: [
                                SizedBox(
                                    height: 68,
                                    child: Row(children: [
                                      Expanded(
                                          child: Text(titles[index],
                                              style: Theme.of(c)
                                                  .textTheme
                                                  .headlineSmall
                                                  ?.copyWith(
                                                      fontWeight:
                                                          FontWeight.w800))),
                                      ValueListenableBuilder(
                                          valueListenable: s.ws.connected,
                                          builder: (_, ok, __) => pill(
                                              ok ? '●  实时' : 'WS 重连中',
                                              ok ? green : gold)),
                                      IconButton(
                                          tooltip: '刷新',
                                          onPressed: () {
                                            s.refresh();
                                            setState(() => revision++);
                                          },
                                          icon: const Icon(Icons.refresh))
                                    ])),
                                if (!wide && infra)
                                  choose(
                                      '$index',
                                      const {
                                        '2': 'PVE',
                                        '3': 'TrueNAS',
                                        '4': '网络'
                                      },
                                      (v) => go(int.parse(v), null)),
                                if (index != 6)
                                  ListenableBuilder(
                                      listenable: s,
                                      builder: (_, __) => s.error == null
                                          ? const SizedBox.shrink()
                                          : Text(s.error!,
                                              maxLines: 2,
                                              overflow: TextOverflow.ellipsis,
                                              style:
                                                  const TextStyle(color: red))),
                                Expanded(
                                    child: SingleChildScrollView(
                                        key: ValueKey((s, index, id)),
                                        padding: const EdgeInsets.only(
                                            top: 10, bottom: 24),
                                        child: page))
                              ])))))
            ])));
      })));
  int revision = 0;
}
