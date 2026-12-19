import 'dart:math' as math;
import 'ui.dart';

class CurvePainter extends CustomPainter {
  final List<num> values, other;
  final Color gridColor;
  final int? marker;
  CurvePainter(this.values, this.other, this.gridColor, [this.marker]);
  @override
  void paint(Canvas c, Size size) {
    final grid = Paint()..color = gridColor;
    for (int i = 0; i <= 4; i++) {
      final y = size.height * i / 4;
      c.drawLine(Offset(0, y), Offset(size.width, y), grid);
    }
    final peak = [...values, ...other].fold<num>(0, math.max);
    final low = [...values, ...other].fold<num>(0, math.min);
    void draw(List<num> data, Color color) {
      if (data.isEmpty) return;
      final path = Path();
      for (int i = 0; i < data.length; i++) {
        final x = size.width * i / math.max(1, data.length - 1);
        final y = size.height *
            (1 - (data[i] - low) / (peak == low ? 1 : peak - low));
        if (i == 0) {
          path.moveTo(x, y);
        } else {
          path.lineTo(x, y);
        }
        if (i == marker) {
          c.drawLine(Offset(x, 0), Offset(x, size.height),
              Paint()..color = color.withOpacity(.5));
        }
        if (i == data.length - 1 || i == marker)
          c.drawCircle(Offset(x, y), 3, Paint()..color = color);
      }
      c.drawPath(
          path,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2
            ..strokeJoin = StrokeJoin.round
            ..color = color);
      path
        ..lineTo(size.width, size.height)
        ..lineTo(0, size.height)
        ..close();
      c.drawPath(
          path,
          Paint()
            ..shader = LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [color.withOpacity(.25), color.withOpacity(.01)])
                .createShader(Offset.zero & size));
    }

    draw(values, blue);
    draw(other, green);
  }

  @override
  bool shouldRepaint(CurvePainter old) => true;
}

Widget chart(BuildContext c, List<num> values,
        [List<num> other = const [], int? marker]) =>
    SizedBox(
        height: 154,
        child: CustomPaint(
            painter: CurvePainter(values, other,
                Theme.of(c).dividerColor.withOpacity(.12), marker)));
Widget live(BuildContext c, String id, Clash status) {
  final s = session(c);
  return ValueListenableBuilder(
      valueListenable: s.rates(id),
      builder: (ctx, list, _) => ValueListenableBuilder(
          valueListenable: s.ws.connected,
          builder: (ctx, online, _) {
            final last = online ? list.lastOrNull : null;
            return stack([
              grid([
                stat('↓ 下载', rate(last?.downBps ?? status.downBps), blue),
                stat('↑ 上传', rate(last?.upBps ?? status.upBps), green)
              ], width: 130),
              if (list.isNotEmpty)
                chart(ctx, list.map((e) => e.downBps).toList(),
                    list.map((e) => e.upBps).toList())
              else
                empty('等待实时流量…')
            ]);
          }));
}

class History extends StatefulWidget {
  final String id;
  final List<String> metrics;
  const History(this.id, this.metrics, {super.key});
  @override
  State<History> createState() => _HistoryState();
}

class _HistoryState extends State<History> {
  String range = '1h';
  String? selected;
  @override
  Widget build(BuildContext context) {
    final api = session(context).api;
    final metric =
        widget.metrics.contains(selected) ? selected! : widget.metrics.first;
    return panel('历史趋势', [
      menu('指标', metric, widget.metrics, (v) => setState(() => selected = v)),
      choose(
          range,
          {
            for (final r in ['1h', '24h', '7d', '30d', '1y']) r: r
          },
          (v) => setState(() => range = v)),
      Fetch(() => api.series(widget.id, metric, range), (s, reload) {
        if (s.points.isEmpty) return empty('所选时间段内暂无样本');
        final avg = s.points.map((p) => p.avg).toList();
        final min = s.points.map((p) => p.min).reduce(math.min),
            max = s.points.map((p) => p.max).reduce(math.max);
        return stack([
          line([
            pill('平均 ${fixed(avg.reduce((a, b) => a + b) / avg.length)}', blue),
            pill('最低 ${fixed(min)}'),
            pill('最高 ${fixed(max)}', gold),
            Text('${s.unit} · ${s.resolution}')
          ]),
          _Inspect(s, key: ValueKey(s)),
          line([
            Text(stamp(s.points.first.ts)),
            const Icon(Icons.arrow_forward, size: 16),
            Text(stamp(s.points.last.ts)),
            IconButton(onPressed: reload, icon: const Icon(Icons.refresh))
          ])
        ]);
      }, key: ValueKey((widget.id, metric, range)))
    ]);
  }
}

class _Inspect extends StatefulWidget {
  final Series series;
  const _Inspect(this.series, {super.key});
  @override
  State<_Inspect> createState() => _InspectState();
}

class _InspectState extends State<_Inspect> {
  int? index;
  @override
  Widget build(BuildContext context) {
    final points = widget.series.points;
    final sample = points[index ?? points.length - 1];
    return stack([
      LayoutBuilder(builder: (c, b) {
        void show(Offset pos) => setState(() => index =
            ((points.length - 1) * (pos.dx / b.maxWidth).clamp(0, 1)).round());
        return GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapDown: (e) => show(e.localPosition),
            onHorizontalDragUpdate: (e) => show(e.localPosition),
            child:
                chart(c, points.map((p) => p.avg).toList(), const [], index));
      }),
      line([
        const Icon(Icons.touch_app_outlined, size: 16),
        Text(stamp(sample.ts)),
        pill('${fixed(sample.avg)} ${widget.series.unit}', blue)
      ])
    ]);
  }
}
