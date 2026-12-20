import 'package:shared_preferences/shared_preferences.dart';

/// 应用配置，持久化到 SharedPreferences（独立安卓桌面 App）。
class AppConfig {
  String serverHost;
  int serverPort;
  String token;
  String homeUrl;

  AppConfig({
    this.serverHost = '',
    this.serverPort = 8899,
    this.token = '',
    this.homeUrl = 'https://www.bing.com',
  });

  String get baseUrl => serverHost.isEmpty
      ? ''
      : 'http://$serverHost:$serverPort';

  bool get configured => serverHost.trim().isNotEmpty;

  Map<String, Object> toMap() => {
        'serverHost': serverHost,
        'serverPort': serverPort,
        'token': token,
        'homeUrl': homeUrl,
      };

  factory AppConfig.fromMap(Map<String, Object> m) => AppConfig(
        serverHost: (m['serverHost'] ?? '') as String,
        serverPort: (m['serverPort'] ?? 8899) as int,
        token: (m['token'] ?? '') as String,
        homeUrl: (m['homeUrl'] ?? 'https://www.bing.com') as String,
      );

  static Future<AppConfig> load() async {
    final p = await SharedPreferences.getInstance();
    return AppConfig(
      serverHost: p.getString('serverHost') ?? '',
      serverPort: p.getInt('serverPort') ?? 8899,
      token: p.getString('token') ?? '',
      homeUrl: p.getString('homeUrl') ?? 'https://www.bing.com',
    );
  }

  Future<void> save() async {
    final p = await SharedPreferences.getInstance();
    await p.setString('serverHost', serverHost);
    await p.setInt('serverPort', serverPort);
    await p.setString('token', token);
    await p.setString('homeUrl', homeUrl);
  }
}
