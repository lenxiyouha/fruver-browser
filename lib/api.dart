import 'dart:convert';
import 'package:http/http.dart' as http;
import 'config.dart';
import 'models.dart';

/// 与 fruver server 通信的客户端
class ApiService {
  final AppConfig config;

  ApiService(this.config);

  Map<String, String> get _headers =>
      config.token.isEmpty ? {} : {'X-Token': config.token};

  Uri _uri(String path, [Map<String, String>? query]) {
    final base = config.baseUrl;
    final q = <String, String>{...?query};
    if (config.token.isNotEmpty) q['token'] = config.token;
    return Uri.parse('$base$path').replace(queryParameters: q.isEmpty ? null : q);
  }

  /// 测试连接
  Future<Map<String, dynamic>> health() async {
    final r = await http.get(_uri('/health'), headers: _headers).timeout(
          const Duration(seconds: 8),
        );
    if (r.statusCode != 200) {
      throw Exception('HTTP ${r.statusCode}');
    }
    return json.decode(r.body) as Map<String, dynamic>;
  }

  /// 服务器网络网页地址：交给服务器抓取、压缩后回传。
  /// 目标网址用 base64url 编码放在 u= 参数里，避免 URL 中出现域名明文
  /// （部分云入口 WAF 会按 google.com 等关键词拦截并返回空 502）。
  String proxyUrl(String target) {
    final encoded = base64Url.encode(utf8.encode(target)).replaceAll('=', '');
    final q = <String, String>{'u': encoded};
    if (config.token.isNotEmpty) q['token'] = config.token;
    return Uri.parse('${config.baseUrl}/proxy')
        .replace(queryParameters: q)
        .toString();
  }

  /// VNC 远程浏览器状态：{ok, running, url, title, page}
  Future<Map<String, dynamic>> vncStatus() async {
    final r = await http
        .get(_uri('/api/vnc/status'), headers: _headers)
        .timeout(const Duration(seconds: 8));
    if (r.statusCode != 200) throw Exception('HTTP ${r.statusCode}');
    return json.decode(r.body) as Map<String, dynamic>;
  }

  /// 让服务器上的真实浏览器打开指定网址，返回 {ok, url, page(noVNC 页面地址)}
  Future<Map<String, dynamic>> vncOpen(String url) async {
    final r = await http
        .post(_uri('/api/vnc/open'), headers: {
          'Content-Type': 'application/json',
          ..._headers,
        }, body: json.encode({'url': url}))
        .timeout(const Duration(seconds: 35));
    final j = json.decode(r.body) as Map<String, dynamic>;
    if (r.statusCode != 200 || j['ok'] != true) {
      throw Exception(j['error'] ?? 'VNC 打开失败');
    }
    return j;
  }

  /// 读取远程浏览器当前网址（切回服务器渲染模式时同步网页用）
  Future<String?> vncCurrent() async {
    final r = await http
        .get(_uri('/api/vnc/current'), headers: _headers)
        .timeout(const Duration(seconds: 8));
    if (r.statusCode != 200) return null;
    final j = json.decode(r.body) as Map<String, dynamic>;
    if (j['ok'] != true) return null;
    final u = (j['url'] ?? '') as String;
    if (u.startsWith('http://') || u.startsWith('https://')) return u;
    return null;
  }

  /// 控制远程浏览器：back / forward / reload
  Future<void> vncAction(String action) async {
    final r = await http
        .post(_uri('/api/vnc/$action'), headers: _headers)
        .timeout(const Duration(seconds: 12));
    if (r.statusCode != 200) {
      String msg = 'HTTP ${r.statusCode}';
      try {
        final j = json.decode(r.body) as Map<String, dynamic>;
        if (j['error'] != null) msg = j['error'].toString();
      } catch (_) {}
      throw Exception(msg);
    }
  }

  /// 安卓桌面（KVM 虚拟机）状态：{ok, running, wsUrl, apkPort}
  Future<Map<String, dynamic>> androidStatus() async {
    final r = await http
        .get(_uri('/api/android/status'), headers: _headers)
        .timeout(const Duration(seconds: 12));
    if (r.statusCode != 200) throw Exception('HTTP ${r.statusCode}');
    return json.decode(r.body) as Map<String, dynamic>;
  }

  /// 确保安卓虚拟机已启动（首次进入安卓模式时调用）
  Future<Map<String, dynamic>> androidStart() async {
    final r = await http
        .post(_uri('/api/android/start'), headers: _headers)
        .timeout(const Duration(seconds: 90));
    if (r.statusCode != 200) throw Exception('HTTP ${r.statusCode}');
    return json.decode(r.body) as Map<String, dynamic>;
  }

  /// 提交任务
  Future<Task> submitTask(String url, String kind,
      {Map<String, dynamic>? options}) async {
    final body = json.encode({
      'url': url,
      'kind': kind,
      'options': options ?? {},
    });
    final r = await http
        .post(_uri('/api/task'), headers: {
          'Content-Type': 'application/json',
          ..._headers,
        }, body: body)
        .timeout(const Duration(seconds: 15));
    final j = json.decode(r.body) as Map<String, dynamic>;
    if (r.statusCode != 200 || j['ok'] != true) {
      throw Exception(j['error'] ?? '提交失败');
    }
    return Task.fromJson(j['task'] as Map<String, dynamic>);
  }

  Future<Task> getTask(String id) async {
    final r = await http.get(_uri('/api/task/$id'), headers: _headers);
    final j = json.decode(r.body) as Map<String, dynamic>;
    if (r.statusCode != 200 || j['ok'] != true) {
      throw Exception(j['error'] ?? '查询失败');
    }
    return Task.fromJson(j['task'] as Map<String, dynamic>);
  }

  Future<List<Task>> listTasks() async {
    final r = await http.get(_uri('/api/tasks'), headers: _headers);
    final j = json.decode(r.body) as Map<String, dynamic>;
    final list = (j['tasks'] ?? []) as List<dynamic>;
    return list.map((e) => Task.fromJson(e as Map<String, dynamic>)).toList();
  }

  Future<void> deleteTask(String id) async {
    final r = await http.delete(_uri('/api/task/$id'), headers: _headers);
    if (r.statusCode != 200) throw Exception('删除失败');
  }

  /// 文件下载直链（浏览器/WebView 可直接打开）
  String fileUrl(String id) => _uri('/api/task/$id/file').toString();
}
