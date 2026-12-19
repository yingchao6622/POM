import 'package:flutter_test/flutter_test.dart';
import 'package:pom/widgets/ui.dart';
import 'package:pom/widgets/chart.dart';

void main() {
  testWidgets('device navigation and chart on compact and wide screens',
      (t) async {
    final d = Device.fromJson({
      'id': 'oc',
      'type': 'openclash',
      'name': 'Mihomo',
      'online': true,
      'latency_ms': 52
    });
    var opened = false;
    for (final width in [320.0, 1100.0]) {
      await t.binding.setSurfaceSize(Size(width, 740));
      await t.pumpWidget(MaterialApp(
          home: Scaffold(
              body: Builder(
                  builder: (c) => stack([
                        grid([
                          deviceCard(d, () => opened = true),
                          panel('流量', [
                            chart(c, [1, 3, 2], [1, 1, 1])
                          ])
                        ])
                      ])))));
      expect(find.text('52 ms'), findsOneWidget);
      await t.tap(find.byTooltip('查看设备'));
      expect(opened, isTrue);
      opened = false;
    }
  });
}
