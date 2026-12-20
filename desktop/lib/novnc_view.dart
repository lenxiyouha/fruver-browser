import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';

/// 内嵌 noVNC 的远程安卓桌面视图。
///
/// 直接加载服务端 nginx 提供的 noVNC 页面（/novnc/vnc.html），由浏览器内核完成
/// WebSocket + RFB 解码渲染；App 只负责传入服务器地址、端口、token 与自动连接参数。
class NovncView extends StatefulWidget {
  final String serverHost;
  final int serverPort;
  final String token;
  const NovncView({
    super.key,
    required this.serverHost,
    required this.serverPort,
    required this.token,
  });

  @override
  State<NovncView> createState() => _NovncViewState();
}

class _NovncViewState extends State<NovncView> {
  WebViewController? _controller;
  bool _loading = true;

  String get _novncUrl {
    final host = widget.serverHost.trim();
    final token = widget.token.trim();
    final path = token.isEmpty ? 'android-ws' : 'android-ws?token=$token';
    final query = {
      'autoconnect': 'true',
      'resize': 'scale',
      'reconnect': 'true',
      'reconnect_delay': '1000',
      'host': host,
      'port': '${widget.serverPort}',
      'path': path,
    };
    return Uri(
      scheme: 'http',
      host: host,
      port: widget.serverPort,
      path: '/novnc/vnc.html',
      queryParameters: query,
    ).toString();
  }

  @override
  void initState() {
    super.initState();
    _initController();
  }

  void _initController() {
    final c = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(Colors.black)
      ..setNavigationDelegate(
        NavigationDelegate(
          onPageStarted: (_) {
            if (mounted) setState(() => _loading = true);
          },
          onPageFinished: (_) {
            if (mounted) setState(() => _loading = false);
          },
          onWebResourceError: (err) {
            if (!mounted) return;
            setState(() => _loading = false);
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text('页面加载失败：${err.description}')),
            );
          },
        ),
      )
      ..loadRequest(Uri.parse(_novncUrl));
    _controller = c;
  }

  @override
  void didUpdateWidget(covariant NovncView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.serverHost != widget.serverHost ||
        oldWidget.serverPort != widget.serverPort ||
        oldWidget.token != widget.token) {
      _initController();
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = _controller;
    if (c == null) {
      return const ColoredBox(
        color: Colors.black,
        child: Center(child: CircularProgressIndicator()),
      );
    }
    return Stack(
      children: [
        Positioned.fill(
          child: WebViewWidget(controller: c),
        ),
        if (_loading)
          const Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: LinearProgressIndicator(minHeight: 2),
          ),
        // 顶部边缘提供轻量控制：刷新重连；其余操作由 noVNC 自带面板完成
        Positioned(
          top: 8,
          right: 8,
          child: SafeArea(
            child: Material(
              color: Colors.black54,
              shape: const CircleBorder(),
              child: IconButton(
                tooltip: '刷新重连',
                icon: const Icon(Icons.refresh, color: Colors.white, size: 20),
                onPressed: () => c.reload(),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
