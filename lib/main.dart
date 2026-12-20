import 'package:flutter/material.dart';
import 'config.dart';
import 'api.dart';
import 'browser_page.dart';
import 'tasks_page.dart';
import 'settings_page.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final config = await AppConfig.load();
  runApp(FruverApp(config: config));
}

class FruverApp extends StatefulWidget {
  final AppConfig config;

  const FruverApp({super.key, required this.config});

  @override
  State<FruverApp> createState() => _FruverAppState();
}

class _FruverAppState extends State<FruverApp> {
  int _tab = 0;
  late ApiService _api;

  // 从浏览器页发起的下载请求
  String? _pendingUrl;
  String? _pendingKind;

  @override
  void initState() {
    super.initState();
    _api = ApiService(widget.config);
  }

  /// 从 VNC 切回时检测到视频：直接提交转码任务并切到任务页等待播放
  Future<void> _onVideoAutoSubmit(String url) async {
    if (!mounted) return;
    setState(() => _tab = 1);
    if (!widget.config.configured) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('请先在「设置」里填写服务器 IP')),
      );
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('检测到视频页面，服务器正在解析转码，完成后可播放'),
        duration: Duration(seconds: 4),
      ),
    );
    try {
      await _api.submitTask(url, 'video');
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('自动提交视频任务失败: $e')),
        );
      }
    }
  }

  void _onDownloadRequest(String url, String kind) {
    setState(() {
      _pendingUrl = url;
      _pendingKind = kind;
      _tab = 1; // 切到任务页
    });
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'fruver browser',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        colorSchemeSeed: const Color(0xFF02569B), // Flutter 蓝
      ),
      home: Scaffold(
        body: IndexedStack(
          index: _tab,
          children: [
            BrowserPage(
              config: widget.config,
              api: _api,
              onDownloadRequest: _onDownloadRequest,
              onVideoAutoSubmit: _onVideoAutoSubmit,
            ),
            TasksPage(
              config: widget.config,
              api: _api,
              initialUrl: _pendingUrl,
              initialKind: _pendingKind,
              active: _tab == 1,
            ),
            SettingsPage(config: widget.config, api: _api),
          ],
        ),
        bottomNavigationBar: BottomNavigationBar(
          currentIndex: _tab,
          onTap: (i) => setState(() => _tab = i),
          selectedItemColor: const Color(0xFF02569B),
          items: const [
            BottomNavigationBarItem(icon: Icon(Icons.web), label: '浏览'),
            BottomNavigationBarItem(icon: Icon(Icons.download), label: '下载/视频'),
            BottomNavigationBarItem(icon: Icon(Icons.settings), label: '设置'),
          ],
        ),
      ),
    );
  }
}
