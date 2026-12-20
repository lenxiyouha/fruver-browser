import 'package:flutter/material.dart';
import 'config.dart';
import 'api.dart';
import 'version.dart';

class SettingsPage extends StatefulWidget {
  final AppConfig config;
  final ApiService api;

  const SettingsPage({super.key, required this.config, required this.api});

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  late final TextEditingController _host;
  late final TextEditingController _port;
  late final TextEditingController _token;
  late final TextEditingController _home;
  String _testResult = '';

  @override
  void initState() {
    super.initState();
    _host = TextEditingController(text: widget.config.serverHost);
    _port = TextEditingController(text: widget.config.serverPort.toString());
    _token = TextEditingController(text: widget.config.token);
    _home = TextEditingController(text: widget.config.homeUrl);
  }

  @override
  void dispose() {
    _host.dispose();
    _port.dispose();
    _token.dispose();
    _home.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    widget.config.serverHost = _host.text.trim();
    widget.config.serverPort = int.tryParse(_port.text.trim()) ?? 8899;
    widget.config.token = _token.text.trim();
    widget.config.homeUrl = _home.text.trim().isEmpty
        ? 'https://www.bing.com'
        : _home.text.trim();
    await widget.config.save();
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('已保存')),
      );
    }
  }

  Future<void> _test() async {
    await _save();
    setState(() => _testResult = '测试中…');
    try {
      final info = await widget.api.health();
      setState(() => _testResult =
          '连接成功 ✅  服务: ${info['service']}  ffmpeg: ${info['ffmpeg'] == true ? 'OK' : '缺失'}');
    } catch (e) {
      setState(() => _testResult = '连接失败 ❌  $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('设置')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const ListTile(
            leading: Icon(Icons.dns),
            title: Text('服务器连接'),
            subtitle: Text('手机通过此地址连接你的服务器'),
          ),
          TextField(
            controller: _host,
            decoration: const InputDecoration(
              labelText: '服务器 IP',
              hintText: '如 192.168.1.10 或服务器公网 IP',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _port,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(
              labelText: '端口',
              hintText: '8899',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _token,
            decoration: const InputDecoration(
              labelText: '访问令牌（服务器未设置可留空）',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 20),
          const ListTile(
            leading: Icon(Icons.home),
            title: Text('浏览器主页'),
          ),
          TextField(
            controller: _home,
            decoration: const InputDecoration(
              hintText: 'https://www.bing.com',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 24),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _save,
                  icon: const Icon(Icons.save),
                  label: const Text('保存'),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: ElevatedButton.icon(
                  onPressed: _test,
                  icon: const Icon(Icons.network_check),
                  label: const Text('测试连接'),
                ),
              ),
            ],
          ),
          if (_testResult.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 16),
              child: Text(
                _testResult,
                style: TextStyle(
                  color: _testResult.contains('成功')
                      ? Colors.green
                      : _testResult.contains('失败')
                          ? Colors.red
                          : Colors.grey,
                  fontSize: 13,
                ),
              ),
            ),
          const SizedBox(height: 24),
          const Card(
            child: Padding(
              padding: EdgeInsets.all(12),
              child: Text(
                '说明：\n'
                '• 本机网络：网页直接用手机流量加载。\n'
                '• 服务器网络：网页由服务器真实浏览器渲染，图片/CSS 内联后回传，更省流量。\n'
                '• 视频/文件：交给服务器高速下载并转码，完成后慢慢下到手机本地播放。\n'
                '• 服务器会在任务完成后按设定时间自动删除文件。',
                style: TextStyle(fontSize: 12, height: 1.5),
              ),
            ),
          ),
          const SizedBox(height: 24),
          Center(
            child: Column(
              children: [
                const Text(
                  'fruver browser',
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 4),
                Text(
                  '版本 $appVersionLabel',
                  style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
        ],
      ),
    );
  }
}
