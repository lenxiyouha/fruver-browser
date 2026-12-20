import 'package:flutter/material.dart';
import 'config.dart';
import 'api.dart';
import 'version.dart';
import 'novnc_view.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final config = await AppConfig.load();
  runApp(FruverDesktopApp(config: config));
}

class FruverDesktopApp extends StatefulWidget {
  final AppConfig config;
  const FruverDesktopApp({super.key, required this.config});

  @override
  State<FruverDesktopApp> createState() => _FruverDesktopAppState();
}

class _FruverDesktopAppState extends State<FruverDesktopApp> {
  late AppConfig _config;
  late ApiService _api;
  int _tab = 0;

  @override
  void initState() {
    super.initState();
    _config = widget.config;
    _api = ApiService(_config);
  }

  void _onConfigChanged(AppConfig c) {
    setState(() {
      _config = c;
      _api = ApiService(c);
      _tab = 0;
    });
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'fruver desktop',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        colorSchemeSeed: const Color(0xFF7B1FA2), // 紫色，与浏览器 App 区分
        brightness: Brightness.dark,
      ),
      home: Scaffold(
        body: IndexedStack(
          index: _tab,
          children: [
            DesktopPage(config: _config, api: _api),
            SettingsPage(
              config: _config,
              api: _api,
              onSaved: _onConfigChanged,
            ),
          ],
        ),
        bottomNavigationBar: BottomNavigationBar(
          currentIndex: _tab,
          onTap: (i) => setState(() => _tab = i),
          items: const [
            BottomNavigationBarItem(
                icon: Icon(Icons.android), label: '安卓桌面'),
            BottomNavigationBarItem(
                icon: Icon(Icons.settings), label: '设置'),
          ],
        ),
      ),
    );
  }
}

/// 安卓桌面主页面：负责启动 VM、确认桌面就绪，然后内嵌 noVNC 页面。
class DesktopPage extends StatefulWidget {
  final AppConfig config;
  final ApiService api;
  const DesktopPage({super.key, required this.config, required this.api});

  @override
  State<DesktopPage> createState() => _DesktopPageState();
}

class _DesktopPageState extends State<DesktopPage> {
  bool _ready = false;
  String _status = '';
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    _start();
  }

  @override
  void didUpdateWidget(covariant DesktopPage old) {
    super.didUpdateWidget(old);
    if (old.config.serverHost != widget.config.serverHost ||
        old.config.serverPort != widget.config.serverPort ||
        old.config.token != widget.config.token) {
      _start();
    }
  }

  Future<void> _start() async {
    if (!widget.config.configured) {
      setState(() {
        _ready = false;
        _status = '请先在「设置」里填写服务器 IP';
      });
      return;
    }
    setState(() {
      _loading = true;
      _ready = false;
      _status = '正在启动安卓虚拟机…（首次约需 30 秒）';
    });
    try {
      await widget.api.androidStart();
      final st = await widget.api.androidStatus();
      if (st['ok'] != true) throw Exception(st['error'] ?? '状态读取失败');
      final ws = (st['wsUrl'] ?? '') as String;
      if (ws.isEmpty) throw Exception('安卓桌面尚未就绪，请稍后重试');
      if (!mounted) return;
      setState(() {
        _ready = true;
        _status = '';
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _status = '启动失败：$e';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_ready) {
      return NovncView(
        serverHost: widget.config.serverHost,
        serverPort: widget.config.serverPort,
        token: widget.config.token,
      );
    }
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.android, size: 72, color: Colors.purple.shade300),
            const SizedBox(height: 20),
            Text(
              'fruver desktop',
              style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
            ),
            const SizedBox(height: 8),
            Text(
              '通过服务器网络运行远程安卓桌面',
              style: TextStyle(color: Colors.grey.shade400, fontSize: 13),
            ),
            const SizedBox(height: 32),
            if (_loading) const CircularProgressIndicator(),
            const SizedBox(height: 16),
            Text(
              _status.isEmpty ? '准备就绪，点击连接' : _status,
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.grey.shade300, fontSize: 13),
            ),
            const SizedBox(height: 24),
            FilledButton.icon(
              onPressed: _loading ? null : _start,
              icon: const Icon(Icons.play_arrow),
              label: const Text('连接安卓桌面'),
            ),
          ],
        ),
      ),
    );
  }
}

/// 设置页：服务器 IP / 端口 / token，并可测试连接。
class SettingsPage extends StatefulWidget {
  final AppConfig config;
  final ApiService api;
  final void Function(AppConfig) onSaved;
  const SettingsPage({
    super.key,
    required this.config,
    required this.api,
    required this.onSaved,
  });

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  late final TextEditingController _host;
  late final TextEditingController _port;
  late final TextEditingController _token;
  String _test = '';
  bool _testing = false;

  @override
  void initState() {
    super.initState();
    _host = TextEditingController(text: widget.config.serverHost);
    _port = TextEditingController(text: widget.config.serverPort.toString());
    _token = TextEditingController(text: widget.config.token);
  }

  @override
  void dispose() {
    _host.dispose();
    _port.dispose();
    _token.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final c = AppConfig(
      serverHost: _host.text.trim(),
      serverPort: int.tryParse(_port.text.trim()) ?? 8899,
      token: _token.text.trim(),
      homeUrl: widget.config.homeUrl,
    );
    await c.save();
    widget.onSaved(c);
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('设置已保存')),
      );
    }
  }

  Future<void> _testConnection() async {
    setState(() {
      _testing = true;
      _test = '测试中…';
    });
    final c = AppConfig(
      serverHost: _host.text.trim(),
      serverPort: int.tryParse(_port.text.trim()) ?? 8899,
      token: _token.text.trim(),
    );
    try {
      final j = await ApiService(c).health();
      setState(() {
        _test = '连接成功：服务端 ${j['version'] ?? '?'}  安卓=${j['android'] == true}';
      });
    } catch (e) {
      setState(() => _test = '连接失败：$e');
    } finally {
      setState(() => _testing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Text('服务器设置',
              style: Theme.of(context).textTheme.headlineSmall),
          const SizedBox(height: 8),
          Text(
            '填写运行 fruver 服务端的机器 IP；安卓桌面在服务器上运行，'
            '本机只负责显示与操作。',
            style: TextStyle(color: Colors.grey.shade400, fontSize: 13),
          ),
          const SizedBox(height: 24),
          TextField(
            controller: _host,
            keyboardType: TextInputType.url,
            decoration: const InputDecoration(
              labelText: '服务器 IP / 域名',
              hintText: '例如 85.137.246.102',
              border: OutlineInputBorder(),
              prefixIcon: Icon(Icons.dns),
            ),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _port,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(
              labelText: '端口',
              hintText: '8899',
              border: OutlineInputBorder(),
              prefixIcon: Icon(Icons.numbers),
            ),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _token,
            decoration: const InputDecoration(
              labelText: '访问令牌（token）',
              hintText: '服务端设置的 token',
              border: OutlineInputBorder(),
              prefixIcon: Icon(Icons.key),
            ),
          ),
          const SizedBox(height: 24),
          Row(
            children: [
              Expanded(
                child: FilledButton.icon(
                  onPressed: _save,
                  icon: const Icon(Icons.save),
                  label: const Text('保存'),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _testing ? null : _testConnection,
                  icon: const Icon(Icons.network_check),
                  label: const Text('测试连接'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 20),
          if (_test.isNotEmpty)
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.black26,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(_test, style: const TextStyle(fontSize: 13)),
            ),
          const SizedBox(height: 40),
          Center(
            child: Text(
              'fruver desktop $appVersionLabel',
              style: TextStyle(color: Colors.grey.shade600, fontSize: 12),
            ),
          ),
        ],
      ),
    );
  }
}
