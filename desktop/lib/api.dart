import 'dart:convert';
import 'package:http/http.dart' as http;
import 'config.dart';

/// 与 fruver server 通信的客户端（独立安卓桌面 App 只需安卓相关接口）。
class ApiService {
  final AppConfig config;
  ApiService(this.config);

  Map<String, String> get _headers =>
      config.token.isEmpty ? {} : {'X-Token': config.token};

  Uri _uri(String path, [Map<String, String>? query]) {
    final q = <String, String>{...?query};
    if (config.token.isNotEmpty) q['token'] = config.token;
    return Uri.parse('${config.baseUrl}$path')
        .replace(queryParameters: q.isEmpty ? null : q);
  }

  Future<Map<String, dynamic>> health() async {
    final r = await http.get(_uri('/health'), headers: _headers).timeout(
          const Duration(seconds: 8),
        );
    if (r.statusCode != 200) throw Exception('HTTP ${r.statusCode}');
    return json.decode(r.body) as Map<String, dynamic>;
  }

  /// 安卓桌面（KVM 虚拟机）状态：{ok, running, wsUrl, apkPort}
  Future<Map<String, dynamic>> androidStatus() async {
    final r = await http
        .get(_uri('/api/android/status'), headers: _headers)
        .timeout(const Duration(seconds: 12));
    if (r.statusCode != 200) throw Exception('HTTP ${r.statusCode}');
    return json.decode(r.body) as Map<String, dynamic>;
  }

  /// 确保安卓虚拟机已启动（首次进入时调用）
  Future<Map<String, dynamic>> androidStart() async {
    final r = await http
        .post(_uri('/api/android/start'), headers: _headers)
        .timeout(const Duration(seconds: 90));
    if (r.statusCode != 200) throw Exception('HTTP ${r.statusCode}');
    return json.decode(r.body) as Map<String, dynamic>;
  }
}
