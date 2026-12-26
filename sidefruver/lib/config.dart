import 'package:shared_preferences/shared_preferences.dart';

class AppConfig {
  String serverBase;
  String token;
  String anisetteBackend;

  AppConfig({
    this.serverBase = 'http://85.137.246.102:8898',
    this.token = 'lll',
    this.anisetteBackend = 'windows',
  });

  String get normalizedBase {
    var s = serverBase.trim();
    while (s.endsWith('/')) {
      s = s.substring(0, s.length - 1);
    }
    return s;
  }

  bool get configured => normalizedBase.isNotEmpty;

  /// Anisette 服务器地址（SideStore / LiveContainer 内填写的地址）
  String get anisetteUrl => '$normalizedBase/anisette';

  /// AltStore / SideStore 软件源地址
  String get sourceUrl => '$normalizedBase/source.json';

  /// LiveContainer IPA 直链
  String get liveContainerIpaUrl => '$normalizedBase/live/LiveContainer.ipa?token=$token';

  /// SideFruver 自身 IPA 直链（用于一键给本软件续签）
  String get selfIpaUrl => '$normalizedBase/live/SideFruver.ipa?token=$token';

  /// 一键续签深链：唤起设备上的 SideStore 引擎，用当前证书重签并覆盖安装 SideFruver 本体
  String get renewSelfUrl =>
      'sidestore://install?url=${Uri.encodeComponent(selfIpaUrl)}';

  Map<String, String> get headers => token.isEmpty ? {} : {'X-SideFruver-Token': token};

  static Future<AppConfig> load() async {
    final p = await SharedPreferences.getInstance();
    return AppConfig(
      serverBase: p.getString('server_base') ?? 'http://85.137.246.102:8898',
      token: p.getString('token') ?? 'lll',
      anisetteBackend: p.getString('backend') ?? 'windows',
    );
  }

  Future<void> save() async {
    final p = await SharedPreferences.getInstance();
    await p.setString('server_base', normalizedBase);
    await p.setString('token', token);
    await p.setString('backend', anisetteBackend);
  }
}
