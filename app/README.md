# POM 客户端

Flutter 3.22+、Dart 3.4+，面向 iOS、Android 和 HarmonyOS NEXT。运行时仅依赖 Flutter SDK。HTTP 和 WebSocket 使用 dart:io，图表由 CustomPainter 绘制。应用不支持浏览器。

## 1. 准备工程

在 app/ 下运行命令。仓库只保留共享源码，平台目录由对应的 Flutter 工具生成。不要使用 --overwrite。正式发布前请用自己的组织标识和签名。

```sh
flutter doctor -v
flutter create --project-name pom --platforms=android,ios .
flutter pub get
flutter analyze
flutter test
flutter devices
flutter run --dart-define=POM_URL=https://pom.example.org
```

| 平台 | 准备和构建 |
| --- | --- |
| Android | 安装 Android SDK 和匹配的 JDK。在 android/app/src/main/AndroidManifest.xml 的 manifest 下确认有 `<uses-permission android:name="android.permission.INTERNET" />`。用 `flutter build apk --release` 构建。 |
| iOS | 在 macOS 上安装 Xcode，打开 ios/Runner.xcworkspace，配置 Team 和 Bundle Identifier。访问局域网时在 Info.plist 中说明 NSLocalNetworkUsageDescription。用 `flutter build ios --release` 构建。 |
| HarmonyOS NEXT | 切换至支持 ohos、Dart 3.4+ 和 Flutter 3.22+ API 的 flutter_flutter 分支，配置 DevEco Studio、HarmonyOS SDK 和签名。按下方命令生成并构建。 |

使用鸿蒙分支提供的 flutter 可执行文件。切换 SDK 时建议使用独立工作副本，确认 flutter doctor 输出匹配所选分支。

```sh
flutter doctor -v
flutter create --project-name pom --platforms=ohos .
flutter pub get
flutter devices
flutter run -d DEVICE_ID
flutter build hap --release
```

在 ohos/entry/src/main/module.json5 的 module.requestPermissions 中确认有 `{ "name": "ohos.permission.INTERNET" }`。不同分支的构建选项可能不同，按该分支的 `flutter build hap -h` 核对。平台工程、签名与权限不会由 Dart 代码修改。

## 2. 连接和配置

1. 启动 POM 后端。演示时在服务端开启 `demo: true`。客户端的“本机 Demo”填入默认地址并清空输入框中的 Token，仍需测试并保存。真机的 127.0.0.1 指向手机自身，Android 官方模拟器访问宿主机可用 http://10.0.2.2:8080。
2. 在“设置”填服务根地址和 Token，不要附加 /api/v1 或 Bearer。测试连接会验证 overview 权限。代理需转发 /api/v1/ 和 /ws/stream 的升级请求及鉴权头。推荐 HTTPS/WSS，明文 HTTP 可能受平台网络策略限制。测试推送需后端已配置通知渠道。
3. 默认每 10 秒刷新当前页设备详情。实时流断开后自动重连，期间通过 REST 刷新总览。流量保留最近 90 个样本，日志保留每台设备最近 300 条。历史页显示返回样本的平均值及区间极值，点击或横拖查看各点。未采集的指标可能为空。
4. 默认使用 MemoryStore。可用 `--dart-define=POM_CONFIG=/应用私有目录/pom.json` 指定可写文件，FileStore 会明文保存 Token。勿使用共享目录。POM_URL 和 POM_TOKEN 可设置编译期默认值，编译产物可提取这些值，请勿将生产凭据编入分发包。

## 3. 代码与验证

| 路径 | 内容 |
| --- | --- |
| lib/main.dart、lib/app.dart | 配置加载、主题、状态注入、底栏和侧栏导航 |
| lib/core/ | 配置接口、REST、实时会话和重连 |
| lib/models/ | 五类设备、总览、历史、告警及 Mihomo 数据结构 |
| lib/pages/、lib/widgets/ | 七个页面、状态卡片、图表、确认弹窗及格式化 |
| test/ | 模型与格式化、回环 HTTP / WebSocket、窄屏和宽屏组件测试 |

无平台工具链时可执行 `flutter pub get`、`flutter analyze`、`flutter test` 和 `flutter build bundle`。最后一条只编译 Flutter 资源包。设备控制会提交真实请求，请先用隔离 Demo 验证。
