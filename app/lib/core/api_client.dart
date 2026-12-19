import 'dart:io';
import 'dart:convert';
import '../models/models.dart';
import 'config.dart';

class ApiError implements Exception {
  final String code, message;
  ApiError(this.code, this.message);
  @override
  String toString() => '$code · $message';
}

class ApiClient {
  final Config config;
  final _http = HttpClient()..connectionTimeout = const Duration(seconds: 8);
  ApiClient(this.config);
  void close() => _http.close(force: true);
  Future<dynamic> _request(String verb, List<String> path,
      {Json? body, Map<String, String>? query}) async {
    final req = await _http.openUrl(
        verb, config.endpoint(['api', 'v1', ...path], query));
    req.followRedirects = false;
    if (config.token.isNotEmpty)
      req.headers
          .set(HttpHeaders.authorizationHeader, 'Bearer ${config.token}');
    if (body != null) {
      req.headers.contentType = ContentType.json;
      req.add(utf8.encode(jsonEncode(body)));
    }
    final res = await req.close().timeout(const Duration(seconds: 30));
    final raw = await utf8.decoder
        .bind(res)
        .join()
        .timeout(const Duration(seconds: 30));
    final status = 'HTTP ${res.statusCode}';
    Json j;
    try {
      j = jsonDecode(raw) as Json;
    } catch (_) {
      throw ApiError(status, '无法解析响应，请检查服务地址');
    }
    if (res.statusCode ~/ 100 != 2 || j['ok'] != true) {
      final e = obj(j['error']);
      throw ApiError(e['code'] ?? status, e['message'] ?? '请求失败');
    }
    return j['data'];
  }

  Future<dynamic> _get(List<String> p, [Map<String, String>? q]) =>
      _request('GET', p, query: q);
  Future<Json> _map(List<String> p, [Map<String, String>? q]) async =>
      await _get(p, q) as Json;
  Future<Overview> overview() async =>
      Overview.fromJson(await _map(['overview']));
  Future<List<Device>> devices() async =>
      rows(await _get(['devices']), Device.fromJson);
  Future<Series> series(String id, String metric, String range) async =>
      Series.fromJson(await _map(['metrics', 'series'],
          {'device_id': id, 'metric': metric, 'range': range}));
  Future<Cluster> cluster(String id) async =>
      Cluster.fromJson(await _map(['pve', id, 'cluster']));
  Future<void> action(String id, Guest g, String action) =>
      _request('POST', ['pve', id, 'nodes', g.node, g.type, g.vmid, 'action'],
          body: {'action': action});
  Future<Nas> nas(String id) async =>
      Nas.fromJson(await _map(['truenas', id, 'status']));
  Future<void> dismiss(String id, String uuid) =>
      _request('POST', ['truenas', id, 'alerts', uuid, 'dismiss']);
  Future<Router> router(String id) async =>
      Router.fromJson(await _map(['mikrotik', id, 'status']));
  Future<void> toggle(String id, String name, bool disabled) =>
      _request('POST', ['mikrotik', id, 'interfaces', name, 'toggle'],
          body: {'disabled': disabled});
  Future<Wrt> wrt(String id) async =>
      Wrt.fromJson(await _map(['openwrt', id, 'status']));
  Future<List<AlertEvent>> alerts([int limit = 50]) async =>
      rows(await _get(['alerts'], {'limit': '$limit'}), AlertEvent.fromJson);
  Future<void> testAlert() => _request('POST', ['alerts', 'test']);
  Future<Clash> clash(String id) async =>
      Clash.fromJson(await _map(['openclash', id, 'status']));
  Future<Map<String, Proxy>> proxies(String id) async {
    final v = await _map(['openclash', id, 'proxies']);
    return obj(v['proxies'] ?? v)
        .map((k, p) => MapEntry(k, Proxy.fromJson({...obj(p), 'name': k})));
  }

  Future<void> select(String id, String group, String name) =>
      _request('PUT', ['openclash', id, 'proxies', group],
          body: {'name': name});
  Future<Map<String, num>> delay(String id, String name,
      {bool group = false,
      String url = 'https://www.gstatic.com/generate_204',
      int timeout = 5000}) async {
    final v = obj(await _request(
        'POST', ['openclash', id, group ? 'groups' : 'proxies', name, 'delay'],
        query: {'url': url, 'timeout': '$timeout'}));
    return group
        ? obj(v['delays']).map((k, d) => MapEntry(k, n(d)))
        : {name: n(v['delay_ms'])};
  }

  Future<Connections> connections(String id) async =>
      Connections.fromJson(await _map(['openclash', id, 'connections']));
  Future<void> disconnect(String id, [String? cid]) => _request(
      'DELETE', ['openclash', id, 'connections', if (cid != null) cid]);
  Future<List<Rule>> rules(String id) async {
    final v = await _get(['openclash', id, 'rules']);
    return rows(obj(v)['rules'] ?? v, Rule.fromJson);
  }

  Future<List<Provider>> providers(String id, String kind) async {
    final v = await _get(['openclash', id, 'providers', kind]);
    final data = obj(v)['providers'] ?? v;
    if (data is List) return rows(data, Provider.fromJson);
    return obj(data)
        .entries
        .map((e) => Provider.fromJson({...obj(e.value), 'name': e.key}))
        .toList();
  }

  Future<void> update(String id, String kind, String name) =>
      _request('PUT', ['openclash', id, 'providers', kind, name]);
  Future<void> patch(String id, Json body) =>
      _request('PATCH', ['openclash', id, 'config'], body: body);
  Future<void> maintain(String id, String operation) =>
      _request('POST', ['openclash', id, operation]);
}
