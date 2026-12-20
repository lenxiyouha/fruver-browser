import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'config.dart';
import 'api.dart';

/// 浏览器页：支持本机网络 / 服务器网络两种模式
class BrowserPage extends StatefulWidget {
  final AppConfig config;
  final ApiService api;
  final void Function(String url, String kind) onDownloadRequest;

  const BrowserPage({
    super.key,
    required this.config,
    required this.api,
    required this.onDownloadRequest,
  });

  @override
  State<BrowserPage> createState() => _BrowserPageState();
}

class _BrowserPageState extends State<BrowserPage> {
  late final WebViewController _controller;
  late final TextEditingController _addr;
  late String _currentUrl;
  bool _loading = false;
  bool _canGoBack = false;
  bool _canGoForward = false;
  DateTime? _lastErrorToast;
  bool _pageLoadedOk = false;   // 主文档是否成功加载完成
  DateTime? _navStartedAt;      // 本次导航开始时间
  String _lastRequestUrl = '';  // 最近一次真正交给 WebView 加载的地址
  int _retryCount = 0;          // 主文档失败自动重试次数（最多 1 次）

  @override
  void initState() {
    super.initState();
    _currentUrl = widget.config.homeUrl;
    _addr = TextEditingController(text: _currentUrl);

    _controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setUserAgent(
          'Mozilla/5.0 (iPhone; CPU iPhone OS 16_0 like Mac OS X) '
          'AppleWebKit/605.1.15 (KHTML, like Gecko) Version/16.0 Mobile/15E148 Safari/604.1')
      ..setNavigationDelegate(NavigationDelegate(
        onPageStarted: (url) {
          _pageLoadedOk = false;
          _navStartedAt = DateTime.now();
          _setLoading(true);
        },
        onPageFinished: (url) async {
          // 主文档成功加载完成：之后任何子资源失败都不再算“加载失败”
          _pageLoadedOk = true;
          _retryCount = 0;
          _setLoading(false);
          _updateNavButtons();
        },
        onWebResourceError: (e) {
          _setLoading(false);
          // iOS 上「取消导航」不会区分：页面还在渲染时又点了刷新/再次跳转，
          // 前一次请求被取消会报 errorCode=-999 (NSURLErrorCancelled)，
          // 且 WebKit 照样回调 isForMainFrame=true。这不是加载失败，必须忽略，
          // 否则会误弹“无法连接服务器”。
          if (e.errorCode == -999) return;
          // 只有「主文档」加载失败才提示；页面里的图片/CSS/字体等
          // 子资源失败（很常见，如 favicon、preload）一律静默忽略，
          // 避免页面明明显示正常却弹“加载失败”误导用户。
          final isMainFrame = e.isForMainFrame ?? false;
          // 兜底：某些 WebView 主文档失败时 isForMainFrame 为 false，
          // 用错误 URL 是否等于当前主文档地址再判断一次
          final errUrl = e.url ?? '';
          final isMainDoc = isMainFrame ||
              (_navStartedAt != null &&
                  errUrl.isNotEmpty &&
                  (errUrl == _lastRequestUrl || errUrl == _currentUrl));
          if (_pageLoadedOk || !isMainDoc) return;

          // 偶发的连接重置 / 抖动：主文档失败先自动重试一次，避免白屏。
          if (_retryCount < 1) {
            _retryCount++;
            Future.delayed(const Duration(milliseconds: 800), () {
              if (mounted) {
                _setLoading(true);
                _controller.loadRequest(Uri.parse(_lastRequestUrl.isNotEmpty
                    ? _lastRequestUrl
                    : _resolve(_currentUrl)));
              }
            });
            return;
          }

          // 主文档失败：8 秒防抖，避免连续弹窗
          final now = DateTime.now();
          if (_lastErrorToast != null &&
              now.difference(_lastErrorToast!).inSeconds < 8) {
            return;
          }
          _lastErrorToast = now;
          if (mounted) {
            final isServer = widget.config.netMode == NetMode.server;
            final timedOut = e.errorCode == -1001 || e.description.contains('timed out');
            final hint = timedOut
                ? '加载超时：服务器响应较慢或网络不稳定，请点刷新重试'
                : (isServer
                    ? '无法连接服务器：请检查 IP、端口、token 是否正确，或服务器是否在线'
                    : '网页加载失败：${e.description}');
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text(hint), duration: const Duration(seconds: 4)),
            );
          }
        },
      ));
    _load(_currentUrl);
  }

  void _setLoading(bool v) {
    if (mounted) setState(() => _loading = v);
  }

  Future<void> _updateNavButtons() async {
    final back = await _controller.canGoBack();
    final fwd = await _controller.canGoForward();
    if (mounted) {
      setState(() {
        _canGoBack = back;
        _canGoForward = fwd;
      });
    }
  }

  /// 根据当前网络模式决定真正加载的地址
  String _resolve(String userUrl) {
    if (widget.config.netMode == NetMode.server) {
      if (!widget.config.configured) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('请先在「设置」里填写服务器 IP')),
        );
        return userUrl;
      }
      return widget.api.proxyUrl(userUrl);
    }
    return userUrl;
  }

  void _load(String userUrl) {
    var normalized = userUrl.trim();
    if (!normalized.contains('://')) normalized = 'https://$normalized';
    _currentUrl = normalized;
    _addr.text = normalized;
    _lastRequestUrl = _resolve(normalized);
    _controller.loadRequest(Uri.parse(_lastRequestUrl));
  }

  void _navigate() {
    final text = _addr.text.trim();
    if (text.isEmpty) return;
    FocusScope.of(context).unfocus();
    _load(text);
  }

  void _switchMode(NetMode mode) {
    if (mode == widget.config.netMode) return;
    setState(() => widget.config.netMode = mode);
    widget.config.save();
    _load(_currentUrl); // 用新模式重新加载当前页
  }

  @override
  void dispose() {
    _addr.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isServer = widget.config.netMode == NetMode.server;
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            // 地址栏
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _addr,
                      onSubmitted: (_) => _navigate(),
                      keyboardType: TextInputType.url,
                      decoration: InputDecoration(
                        hintText: '输入网址，如 bing.com',
                        prefixIcon: const Icon(Icons.search),
                        contentPadding:
                            const EdgeInsets.symmetric(vertical: 0, horizontal: 12),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(24),
                        ),
                      ),
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.arrow_forward),
                    onPressed: _navigate,
                    tooltip: '前往',
                  ),
                ],
              ),
            ),
            // 网络模式切换
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Row(
                children: [
                  const Icon(Icons.public, size: 18),
                  const SizedBox(width: 8),
                  Expanded(
                    child: CupertinoSegmentedControl<NetMode>(
                      groupValue: widget.config.netMode,
                      onValueChanged: (mode) => _switchMode(mode),
                      children: const {
                        NetMode.local: Padding(
                          padding: EdgeInsets.symmetric(vertical: 8),
                          child: Text('本机网络'),
                        ),
                        NetMode.server: Padding(
                          padding: EdgeInsets.symmetric(vertical: 8),
                          child: Text('服务器网络'),
                        ),
                      },
                    ),
                  ),
                ],
              ),
            ),
            if (isServer)
              Padding(
                padding: const EdgeInsets.only(top: 6, left: 12, right: 12),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(Icons.cloud_done, size: 14, color: Colors.green.shade700),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        '经服务器 ${widget.config.serverHost} 渲染（资源由服务器代理，省流量）',
                        style: TextStyle(fontSize: 12, color: Colors.green.shade700),
                      ),
                    ),
                  ],
                ),
              ),
            if (_loading)
              Column(
                children: [
                  const LinearProgressIndicator(minHeight: 2),
                  if (isServer)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 4),
                      child: Text('服务器正在渲染页面，请稍候…',
                          style: TextStyle(fontSize: 11, color: Colors.grey)),
                    ),
                ],
              ),
            // WebView
            Expanded(child: WebViewWidget(controller: _controller)),
            // 底部工具栏
            BottomAppBar(
              height: 56,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceAround,
                children: [
                  IconButton(
                    icon: const Icon(Icons.arrow_back),
                    onPressed: _canGoBack ? () => _controller.goBack() : null,
                    tooltip: '后退',
                  ),
                  IconButton(
                    icon: const Icon(Icons.arrow_forward),
                    onPressed:
                        _canGoForward ? () => _controller.goForward() : null,
                    tooltip: '前进',
                  ),
                  IconButton(
                    icon: const Icon(Icons.refresh),
                    onPressed: () => _controller.reload(),
                    tooltip: '刷新',
                  ),
                  IconButton(
                    icon: const Icon(Icons.video_file),
                    onPressed: () =>
                        widget.onDownloadRequest(_currentUrl, 'video'),
                    tooltip: '用服务器下载此视频',
                  ),
                  IconButton(
                    icon: const Icon(Icons.file_download),
                    onPressed: () =>
                        widget.onDownloadRequest(_currentUrl, 'file'),
                    tooltip: '用服务器下载此文件',
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
