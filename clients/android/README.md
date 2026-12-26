# POM Android

原生 Kotlin、Compose Material 3 客户端。直接连接 POM 后端，不需要 Flutter，也不保存设备管理员凭据。

## 1. 打开和编译

1. 在 Android Studio 用 **Open** 打开 `clients/android`，选择 Gradle JDK 17。SDK Manager 安装 Android SDK Platform 35、Build-Tools 35.0.0 与 Platform-Tools。支持 Android 8.0（API 26）及以上，目标 API 35。
2. 使用工程自带的 Gradle 8.9 Wrapper 同步。首次构建需能访问 Gradle 分发站点、Google Maven 和 Maven Central。项目使用 AGP 8.7.3、Kotlin 2.0.21 及同版本 Compose、Serialization 插件。命令行请配置 `JAVA_HOME`、`ANDROID_HOME`，或由 Android Studio 在本地生成含 `sdk.dir` 的 `local.properties`。
3. 在本目录执行以下命令。Windows 使用 `gradlew.bat`。若 Wrapper 文件缺失，先用本机 Gradle 8.9 执行 `gradle wrapper --gradle-version 8.9 --distribution-type bin`。

```sh
./gradlew :app:testDebugUnitTest :app:lintDebug :app:assembleDebug
adb install -r app/build/outputs/apk/debug/app-debug.apk
```

Debug APK 位于 `app/build/outputs/apk/debug/app-debug.apk`。正式分发请在 Android Studio 的 Generate Signed Bundle / APK 中使用自己的签名密钥。

## 2. 连接 Demo

1. 参照[后端说明](../../backend/README.md)启动 Demo。也可以在已安装 Go 1.23+ 的开发机上从仓库根目录执行以下命令。示例默认使用模拟设备、空 Token，数据写入后端配置指定的 SQLite 文件。

```sh
cd backend
POM_LISTEN=127.0.0.1:8080 go run ./cmd/server -config config.example.yaml
```

2. 首次进入设置，Android 官方模拟器填 `http://10.0.2.2:8080`，Token 留空。USB 真机可以执行 `adb reverse tcp:8080 tcp:8080`，填 `http://127.0.0.1:8080`。点击「测试连接」验证总览鉴权，再点「加密保存」。修改地址会清空输入框中的旧 Token。
3. 点击总览设备可直达对应控制页。历史从首次采样开始，点按或横拖曲线查看采样值。区间 avg 为返回各点 avg 的算术平均值，min、max 取各点极值。统计页可输入[契约](../../docs/architecture.md)中的自定义指标名。
4. Demo 的控制状态在后端重启后重置。默认没有通知渠道，测试通知会返回错误。配置实际渠道后，测试会向渠道发出通知。

首次安装默认使用 UniFi 深海玻璃，外观跟随系统。设置中可切换五套风格。网络页提供网络流、房间和设备列表。配置后端令牌后，可在「编排拓扑」中维护房间与上下级关系，在「接口精选/别名」中调整展示。设备管理支持添加 SNMP v2c 或 v3 交换机，地址可填写主机名或 IP，默认端口为 161。

## 3. 生产部署与运行边界

1. 仅 Debug 的网络配置允许明文 HTTP，限可信内网调试。Release 禁止明文，请使用受信任证书的 HTTPS 根地址，不含 `/api/v1`、查询串或用户信息。反向代理需同时转发 `/api/v1/*`、`/ws/stream`，支持 WebSocket Upgrade 并保留 Authorization 头。客户端不跟随重定向。
2. 后端设置强随机 `server.api_token`。REST 与 WebSocket 均使用 Bearer 请求头。地址和 Token 由 Android Keystore AES-GCM 加密后存入 SharedPreferences，密钥失效或清除应用数据后需要重新配置。持有令牌即可调用控制接口，请限制访问范围。
3. 应用在前台订阅总览、流量和日志，断线按 1 至 30 秒退避重连。设备状态随后端新采样刷新，可点右上角手动刷新。OpenClash 页仅保留最近 300 条日志。桌面组件显示上次收到的在线数、告警和速率，点击打开应用，无后台定时刷新。
4. MikroTik 接口只读，可查看 DHCP 租约。OpenWrt 契约只提供状态和历史查询。停止虚拟机可能中断访问，请先确认目标。
