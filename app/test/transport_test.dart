import 'dart:async';
import 'dart:io';
import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:pom/core/config.dart';
import 'package:pom/core/api_client.dart';
import 'package:pom/core/ws_client.dart';

void main() {
  test('loopback REST, bearer, envelope, paths and WebSocket', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final config =
        Config(base: 'http://127.0.0.1:${server.port}/pom', token: 'test');
    final client = ApiClient(config);
    final received = Completer<String>();
    final ws = WsClient(config,
        (channel, id, data) => received.complete('$channel/$id/${data["up"]}'));
    addTearDown(() async {
      client.close();
      ws.close();
      await server.close(force: true);
    });
    server.listen((r) async {
      expect(r.headers.value('authorization'), 'Bearer test');
      if (WebSocketTransformer.isUpgradeRequest(r)) {
        expect(r.uri.queryParameters['channels'], 'overview,traffic,logs');
        final socket = await WebSocketTransformer.upgrade(r);
        socket.listen((_) {}, onDone: () {
          socket.close();
        });
        socket
            .add('{"channel":"traffic","device_id":"oc","payload":{"up":15}}');
        return;
      }
      if (r.method == 'PUT') {
        expect(r.uri.pathSegments,
            ['pom', 'api', 'v1', 'openclash', 'a', 'proxies', '组/1']);
        expect(
            jsonDecode(await utf8.decoder.bind(r).join()), {'name': 'HK 01'});
        r.response.write('{"ok":true}');
      } else {
        r.response.statusCode = 401;
        r.response
            .write('{"ok":false,"error":{"code":"AUTH","message":"denied"}}');
      }
      await r.response.close();
    });
    await client.select('a', '组/1', 'HK 01');
    await expectLater(client.overview(),
        throwsA(isA<ApiError>().having((e) => e.code, 'code', 'AUTH')));
    ws.run();
    expect(await received.future.timeout(const Duration(seconds: 3)),
        'traffic/oc/15');
  });
}
