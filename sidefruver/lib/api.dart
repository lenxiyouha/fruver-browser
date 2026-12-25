import 'dart:convert';
import 'package:http/http.dart' as http;
import 'config.dart';

class ApiService {
  final AppConfig config;
  ApiService(this.config);

  Uri _uri(String path, {Map<String, String>? query}) {
    final base = config.normalizedBase;
    final u = Uri.parse('$base$path');
    final q = <String, String>{...u.queryParameters, if (query != null) ...query};
    if (config.token.isNotEmpty) q['token'] = config.token;
    return u.replace(queryParameters: q);
  }

  Future<Map<String, dynamic>> _getJson(String path,
      {Map<String, String>? query, Duration timeout = const Duration(seconds: 8)}) async {
    final r = await http.get(_uri(path, query: query), headers: config.headers).timeout(timeout);
    return jsonDecode(r.body) as Map<String, dynamic>;
  }

  /// 服务端总体状态（anisette / LiveContainer）
  Future<Map<String, dynamic>> health() => _getJson('/health');

  /// 检测 Anisette V1 头（?backend=）
  Future<Map<String, dynamic>> anisetteV1() async {
    final r = await http
        .get(_uri('/anisette/', query: {'backend': config.anisetteBackend}),
            headers: config.headers)
        .timeout(const Duration(seconds: 12));
    return {
      'status': r.statusCode,
      'ok': r.statusCode == 200,
      'hasMd': r.body.contains('X-Apple-I-MD') || r.headers.containsKey('X-Apple-I-MD'),
      'body': r.body.length > 300 ? '${r.body.substring(0, 300)}…' : r.body,
    };
  }

  /// Anisette V3 client_info
  Future<Map<String, dynamic>> anisetteClientInfo() async {
    final r = await http
        .get(_uri('/anisette/v3/client_info', query: {'backend': config.anisetteBackend}),
            headers: config.headers)
        .timeout(const Duration(seconds: 12));
    return {'status': r.statusCode, 'ok': r.statusCode == 200, 'body': r.body};
  }

  /// 服务器一键拉取 / 刷新 LiveContainer IPA
  Future<Map<String, dynamic>> refreshLiveContainer() async {
    final r = await http
        .post(_uri('/api/livecontainer/refresh'), headers: config.headers)
        .timeout(const Duration(seconds: 120));
    return jsonDecode(r.body) as Map<String, dynamic>;
  }
}
