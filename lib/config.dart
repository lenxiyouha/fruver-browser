import 'package:shared_preferences/shared_preferences.dart';

/// 网络模式：本机直连（走手机网络） / 服务器中转（走服务器网络） / VNC（操作服务器上的真实浏览器）
enum NetMode { local, server, vnc }

/// 应用配置，持久化到 SharedPreferences
class AppConfig {
  String serverHost;
  int serverPort;
  String token;
  NetMode netMode;
  String homeUrl;

  AppConfig({
    this.serverHost = '',
    this.serverPort = 8899,
    this.token = '',
    this.netMode = NetMode.server,
    this.homeUrl = 'https://www.bing.com',
  });

  /// 服务器基地址，例如 http://192.168.1.10:8899
  String get baseUrl => serverHost.isEmpty
      ? ''
      : 'http://$serverHost:$serverPort';

  bool get configured => serverHost.trim().isNotEmpty;

  Map<String, Object> toMap() => {
        'serverHost': serverHost,
        'serverPort': serverPort,
        'token': token,
        'netMode': netMode.index,
        'homeUrl': homeUrl,
      };

  factory AppConfig.fromMap(Map<String, Object> m) => AppConfig(
        serverHost: (m['serverHost'] ?? '') as String,
        serverPort: (m['serverPort'] ?? 8899) as int,
        token: (m['token'] ?? '') as String,
        netMode: NetMode.values[(m['netMode'] ?? 1) as int],
        homeUrl: (m['homeUrl'] ?? 'https://www.bing.com') as String,
      );

  static Future<AppConfig> load() async {
    final p = await SharedPreferences.getInstance();
    return AppConfig(
      serverHost: p.getString('serverHost') ?? '',
      serverPort: p.getInt('serverPort') ?? 8899,
      token: p.getString('token') ?? '',
      netMode: NetMode.values[p.getInt('netMode') ?? 1],
      homeUrl: p.getString('homeUrl') ?? 'https://www.bing.com',
    );
  }

  Future<void> save() async {
    final p = await SharedPreferences.getInstance();
    await p.setString('serverHost', serverHost);
    await p.setInt('serverPort', serverPort);
    await p.setString('token', token);
    await p.setInt('netMode', netMode.index);
    await p.setString('homeUrl', homeUrl);
  }
}
