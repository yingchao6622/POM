import 'package:flutter_test/flutter_test.dart';
import 'package:pom/models/models.dart';
import 'package:pom/widgets/format.dart';

void main() {
  test('overview summary and nullable device status', () {
    final v = Overview.fromJson({
      'summary': {
        'alerts_count': 2,
        'devices_online': 1,
        'openclash_mode': 'rule',
        'nodes_total': 3
      },
      'devices': [
        {'online': true, 'last_seen': null}
      ]
    });
    expect(v.devices.single.lastSeen, isNull);
    expect(v.summary.alerts, 2);
    expect(v.summary.pveNodes, 3);
    expect(v.summary.openclash.mode, 'rule');
  });
  test('mixed numeric formats and local timestamps', () {
    final s = Series.fromJson({
      'points': [
        {'ts': '2026-01-01T00:00:00Z', 'avg': '2.5', 'max': 4, 'min': 1}
      ]
    });
    expect(s.points.single.avg, 2.5);
    expect(s.points.single.ts!.toUtc(), DateTime.utc(2026));
    expect(Guest.fromJson({'vmid': 101}).vmid, '101');
    expect(
        Wrt.fromJson({
          'load': [1, 2.5, 3]
        }).load,
        [1, 2.5, 3]);
    expect(
        Router.fromJson({
          'dhcp_leases': [
            {'host-name': 'desktop'}
          ]
        }).dhcpLeases.single.hostName,
        'desktop');
    expect(
        Nas.fromJson({
          'pools': [
            {'healthy': false}
          ]
        }).pools.single.healthy,
        isFalse);
  });
  test('Mihomo connection and proxy', () {
    expect(
        Connections.fromJson({
          'connections': [
            {
              'metadata': {'destinationPort': 443}
            }
          ]
        }).connections.single.metadata.destinationPort,
        '443');
    expect(
        Proxy.fromJson({
          'history': [
            {'delay': 25}
          ]
        }).history.single.delay,
        25);
  });
  test('formatting', () {
    expect(bytes(0), '0 B');
    expect(rate(1024), '1.0 KiB/s');
    expect(bytes(1073741824), '1.0 GiB');
    expect(duration(90060), '1 天 1 时 1 分');
  });
}
