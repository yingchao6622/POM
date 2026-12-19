import 'dart:io';
import 'package:flutter/material.dart';
import 'core/config.dart';
import 'app.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  const path = String.fromEnvironment('POM_CONFIG');
  final ConfigStore store =
      path.isEmpty ? MemoryStore() : FileStore(File(path));
  Config config;
  try {
    config = await store.read();
  } catch (_) {
    config = const Config();
    debugPrint('无法读取配置，已使用默认值');
  }
  runApp(PomApp(store, config));
}
