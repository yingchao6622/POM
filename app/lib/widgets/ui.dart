import 'dart:async';
import 'package:flutter/material.dart' hide Router;
import '../core/ws_client.dart';
import '../models/models.dart';
import 'format.dart';
export 'package:flutter/material.dart' hide Router;
export '../core/ws_client.dart';
export '../models/models.dart';
export 'format.dart';

class Scope extends InheritedWidget {
  final Session session;
  final int revision;
  final void Function(int, String?) go;
  const Scope(this.session, this.go, this.revision,
      {required super.child, super.key});
  @override
  bool updateShouldNotify(Scope oldWidget) =>
      session != oldWidget.session || revision != oldWidget.revision;
}

Scope scope(BuildContext c) => c.dependOnInheritedWidgetOfExactType<Scope>()!;
Session session(BuildContext c) => scope(c).session;
const green = Color(0xff13ac82),
    gold = Color(0xffdf9719),
    red = Color(0xffed5964),
    blue = Color(0xff5487f5);
Color latency(num v) => v <= 0 || v >= 300
    ? red
    : v >= 120
        ? gold
        : green;
Color usage(num v) => v >= 90
    ? red
    : v >= 70
        ? gold
        : green;
Widget pill(String text, [Color color = green]) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
    decoration: BoxDecoration(
        color: color.withOpacity(.13), borderRadius: BorderRadius.circular(30)),
    child: Text(text,
        style: TextStyle(
            fontSize: 12, fontWeight: FontWeight.w700, color: color)));
Widget line(List<Widget> items) => Wrap(
    spacing: 8,
    runSpacing: 6,
    crossAxisAlignment: WrapCrossAlignment.center,
    children: items);
Widget stack(List<Widget> items) =>
    Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      for (final w in items)
        Padding(padding: const EdgeInsets.only(bottom: 10), child: w)
    ]);
Widget panel(String title, List<Widget> items, {Widget? action}) => Card(
    margin: const EdgeInsets.only(bottom: 12),
    elevation: 0,
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
    child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 6),
        child: stack([
          Row(children: [
            Expanded(
                child: Text(title,
                    style: const TextStyle(
                        fontSize: 16, fontWeight: FontWeight.w700))),
            if (action != null) action
          ]),
          ...items
        ])));
Widget grid(List<Widget> children, {double width = 290}) =>
    LayoutBuilder(builder: (c, b) {
      final count = ((b.maxWidth + 12) / (width + 12)).floor().clamp(1, 5);
      return Wrap(spacing: 12, runSpacing: 4, children: [
        for (final child in children)
          SizedBox(width: (b.maxWidth + 12) / count - 12, child: child)
      ]);
    });
Widget stat(String label, String value, [Color? color]) => stack([
      Text(label, style: const TextStyle(fontSize: 12)),
      Text(value,
          style: TextStyle(
              fontWeight: FontWeight.bold,
              fontSize: 21,
              color: color,
              letterSpacing: -.5))
    ]);
Widget meter(String label, num used, [num? total]) {
  final pct = total == null
      ? used
      : total > 0
          ? 100 * used / total
          : 0;
  return stack([
    Text(
        '$label   ${fixed(pct)}%  ${total == null ? "" : "·  ${bytes(used)} / ${bytes(total)}"}'),
    LinearProgressIndicator(
        value: (pct / 100).clamp(0, 1).toDouble(),
        borderRadius: BorderRadius.circular(8),
        minHeight: 7,
        color: usage(pct))
  ]);
}

Widget choose(String current, Map<String, String> options,
        ValueChanged<String> change) =>
    line([
      for (final e in options.entries)
        ChoiceChip(
            showCheckmark: false,
            label: Text(e.value),
            selected: e.key == current,
            onSelected: (_) => change(e.key))
    ]);
Widget menu(String label, String current, Iterable<String> options,
        ValueChanged<String> change) =>
    DropdownButtonFormField<String>(
        key: ValueKey((label, current)),
        isExpanded: true,
        decoration: InputDecoration(labelText: label),
        value: current,
        items: [
          for (final k in options.toSet())
            DropdownMenuItem(
                value: k, child: Text(k, overflow: TextOverflow.ellipsis))
        ],
        onChanged: (v) {
          if (v != null) change(v);
        });
Widget search(String label, ValueChanged<String> fn) => TextField(
    decoration:
        InputDecoration(prefixIcon: const Icon(Icons.search), hintText: label),
    onChanged: fn);
Widget empty([String message = '暂无数据']) => Padding(
    padding: const EdgeInsets.all(18), child: Center(child: Text(message)));
Widget deviceCard(Device d, VoidCallback open) => panel(
    d.name,
    [
      Text('${d.type.toUpperCase()}   ·   ${d.id}'),
      line([
        pill(d.online ? '在线' : '离线', d.online ? green : red),
        if (d.online)
          pill('${d.latencyMs} ms',
              d.latencyMs == 0 ? green : latency(d.latencyMs))
      ]),
      if (d.error.isNotEmpty) Text(d.error)
    ],
    action: IconButton(
        onPressed: open,
        tooltip: '查看设备',
        icon: const Icon(Icons.arrow_outward)));
Widget alertList(List<AlertEvent> alerts) => alerts.isEmpty
    ? empty('暂无告警')
    : stack([
        for (final a in alerts)
          ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(a.message),
              subtitle: Text('${a.deviceId} · ${stamp(a.timestamp)}'),
              leading: pill(a.level, a.level == 'info' ? blue : red))
      ]);

void toast(BuildContext c, String text) {
  if (c.mounted)
    ScaffoldMessenger.of(c)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
}

Future<void> run(BuildContext c, Future<void> Function() task,
    {String? confirm, VoidCallback? reload}) async {
  if (confirm != null &&
      await showDialog<bool>(
              context: c,
              builder: (ctx) => AlertDialog(
                      title: const Text('确认操作'),
                      content: Text(confirm),
                      actions: [
                        TextButton(
                            onPressed: () => Navigator.pop(ctx),
                            child: const Text('取消')),
                        FilledButton(
                            onPressed: () => Navigator.pop(ctx, true),
                            child: const Text('确认'))
                      ])) !=
          true) return;
  if (!c.mounted) return;
  try {
    await task();
    if (c.mounted) {
      toast(c, '操作成功');
      reload?.call();
    }
  } catch (e) {
    if (c.mounted) toast(c, '$e');
  }
}

class Fetch<T> extends StatefulWidget {
  final Future<T> Function() load;
  final Widget Function(T, VoidCallback) render;
  final int seconds;
  const Fetch(this.load, this.render, {super.key, this.seconds = 0});
  @override
  State<Fetch<T>> createState() => _FetchState<T>();
}

class _FetchState<T> extends State<Fetch<T>> {
  Timer? timer;
  T? value;
  String? error;
  bool busy = false;
  @override
  void initState() {
    super.initState();
    load();
    if (widget.seconds > 0)
      timer = Timer.periodic(Duration(seconds: widget.seconds), (_) => load());
  }

  int? revision;
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final next = scope(context).revision;
    if (revision != null && revision != next) load();
    revision = next;
  }

  Future<void> load() async {
    if (busy || !mounted) return;
    busy = true;
    try {
      value = await widget.load();
      error = null;
    } catch (e) {
      error = e.toString();
    }
    busy = false;
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (error != null)
          ListTile(
              title: Text(error!),
              trailing:
                  IconButton(onPressed: load, icon: const Icon(Icons.refresh))),
        if (value != null)
          KeyedSubtree(
              key: const ValueKey('content'),
              child: widget.render(value as T, load))
        else if (error == null)
          const LinearProgressIndicator()
      ]);
}

class Devices extends StatefulWidget {
  final Set<String> types;
  final Widget Function(Device) render;
  final String? initial;
  const Devices(this.types, this.render, {super.key, this.initial});
  @override
  State<Devices> createState() => _DevicesState();
}

class _DevicesState extends State<Devices> {
  late String? id = widget.initial;
  @override
  Widget build(BuildContext context) {
    final s = session(context);
    return ListenableBuilder(
        listenable: s,
        builder: (c, _) {
          final items = s.overview?.devices
              .where((d) => widget.types.contains(d.type))
              .toList();
          if (items == null) return empty(s.error ?? '正在连接…');
          if (items.isEmpty) return empty('未配置此类设备');
          final d =
              items.firstWhere((e) => e.id == id, orElse: () => items.first);
          return stack([
            choose(d.id, {for (final i in items) i.id: i.name},
                (v) => setState(() => id = v)),
            KeyedSubtree(key: ValueKey(d.id), child: widget.render(d))
          ]);
        });
  }
}
