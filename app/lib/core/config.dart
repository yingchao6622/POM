import 'dart:io';
import 'dart:convert';
import 'package:flutter/material.dart';

class Config {
  static const local = 'http://127.0.0.1:8080';
  final String base, token;
  final int seconds;
  final ThemeMode theme;
  const Config(
      {this.base = const String.fromEnvironment('POM_URL', defaultValue: local),
      this.token = const String.fromEnvironment('POM_TOKEN'),
      this.seconds = 10,
      this.theme = ThemeMode.system});
  Uri endpoint(List<String> path, [Map<String, String>? query]) {
    final u = Uri.parse(base);
    if (!['http', 'https'].contains(u.scheme) ||
        u.host.isEmpty ||
        u.hasQuery ||
        u.hasFragment ||
        u.userInfo.isNotEmpty) throw const FormatException('请填写有效的 HTTP(S) 地址');
    if (path.any((s) => s.isEmpty || s == '.' || s == '..'))
      throw const FormatException('无效的路径参数');
    return u.replace(
        pathSegments: [...u.pathSegments.where((s) => s.isNotEmpty), ...path],
        queryParameters: query);
  }
}

abstract interface class ConfigStore {
  Future<Config> read();
  Future<void> save(Config c);
}

class MemoryStore implements ConfigStore {
  Config value = const Config();
  Future<Config> read() async => value;
  Future<void> save(Config c) async {
    value = c;
  }
}

class FileStore implements ConfigStore {
  final File file;
  FileStore(this.file);
  Future<Config> read() async {
    if (!await file.exists()) return const Config();
    final j = jsonDecode(await file.readAsString());
    final c = Config(
        base: j['base'],
        token: j['token'],
        seconds: j['seconds'],
        theme: ThemeMode.values.byName(j['theme']));
    c.endpoint([]);
    if (c.seconds < 1) throw const FormatException();
    return c;
  }

  Future<void> save(Config c) async {
    await file.parent.create(recursive: true);
    final tmp = File('${file.path}.tmp');
    await tmp.writeAsString(
        jsonEncode({
          'base': c.base,
          'token': c.token,
          'seconds': c.seconds,
          'theme': c.theme.name
        }),
        flush: true);
    await tmp.rename(file.path);
  }
}
