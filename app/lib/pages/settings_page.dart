import '../widgets/ui.dart';
import '../core/config.dart';
import '../core/api_client.dart';

class SettingsPage extends StatefulWidget {
  final Config config;
  final Future<void> Function(Config) apply;
  const SettingsPage(this.config, this.apply, {super.key});
  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  late final url = TextEditingController(text: widget.config.base);
  late final token = TextEditingController(text: widget.config.token);
  late final seconds = TextEditingController(text: '${widget.config.seconds}');
  late ThemeMode mode = widget.config.theme;
  @override
  void dispose() {
    url.dispose();
    token.dispose();
    seconds.dispose();
    super.dispose();
  }

  Config read() {
    final interval = int.tryParse(seconds.text);
    if (interval == null || interval < 1 || interval > 86400)
      throw const FormatException('请输入 1 至 86400 秒');
    return Config(
        base: url.text.trim(),
        token: token.text.trim(),
        seconds: interval,
        theme: mode)
      ..endpoint([]);
  }

  @override
  Widget build(BuildContext context) {
    final s = session(context);
    return stack([
      panel('服务连接', [
        TextField(
            controller: url,
            keyboardType: TextInputType.url,
            decoration: const InputDecoration(labelText: '后端地址')),
        TextField(
            controller: token,
            obscureText: true,
            enableSuggestions: false,
            autocorrect: false,
            decoration: const InputDecoration(labelText: 'API Token（可选）')),
        TextField(
            controller: seconds,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(labelText: '刷新间隔（秒）')),
        line([
          TextButton(
              onPressed: () {
                url.text = Config.local;
                token.clear();
              },
              child: const Text('本机 Demo')),
          OutlinedButton(
              onPressed: () => run(context, () async {
                    final client = ApiClient(read());
                    try {
                      await client.overview();
                    } finally {
                      client.close();
                    }
                  }),
              child: const Text('测试连接'))
        ]),
        const Text('Demo 需后端开启 demo 模式。真机请填写可访问的服务地址，建议使用 HTTPS。'),
        choose(mode.name, const {'system': '跟随系统', 'light': '浅色', 'dark': '深色'},
            (v) => setState(() => mode = ThemeMode.values.byName(v))),
        FilledButton(
            onPressed: () => run(context, () async {
                  await widget.apply(read());
                }),
            child: const Text('保存并应用'))
      ]),
      panel(
          '当前服务 · 告警记录',
          [
            Fetch(() => s.api.alerts(), (v, _) => alertList(v),
                seconds: s.config.seconds)
          ],
          action: TextButton(
              onPressed: () =>
                  run(context, s.api.testAlert, confirm: '向当前服务配置的通知渠道发送测试告警？'),
              child: const Text('测试推送'))),
      panel('POM  /  1.0', [
        const Text(
            'iOS · Android · HarmonyOS NEXT\n使用 Dart 网络与自绘图表。默认配置仅在内存中保留，可通过 POM_CONFIG 指定应用私有文件。')
      ])
    ]);
  }
}
