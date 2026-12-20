import 'dart:convert';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'config.dart';
import 'api.dart';
import 'vnc/vnc_view.dart';

/// 浏览器页：支持 本机网络 / 服务器网络 / VNC 模式（直接操作服务器上的真实浏览器）
class BrowserPage extends StatefulWidget {
  final AppConfig config;
  final ApiService api;
  final void Function(String url, String kind) onDownloadRequest;
  /// 从 VNC 切回时检测到视频页面：交给 App 自动提交视频解析/转码任务
  final Future<void> Function(String url) onVideoAutoSubmit;

  const BrowserPage({
    super.key,
    required this.config,
    required this.api,
    required this.onDownloadRequest,
    required this.onVideoAutoSubmit,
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

  bool get _isVnc => widget.config.netMode == NetMode.vnc;
  bool get _isAndroid => widget.config.netMode == NetMode.android;
  String? _androidWsUrl;
  String _androidStatus = '';

  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(msg), duration: const Duration(seconds: 4)),
    );
  }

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
          if (!_isVnc) _updateNavButtons();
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
                _controller.loadRequest(Uri.parse(
                    _lastRequestUrl.isNotEmpty ? _lastRequestUrl : _currentUrl));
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
            final isServer = widget.config.netMode != NetMode.local;
            final timedOut =
                e.errorCode == -1001 || e.description.contains('timed out');
            final hint = timedOut
                ? '加载超时：服务器响应较慢或网络不稳定，请点刷新重试'
                : (isServer
                    ? '无法连接服务器：请检查 IP、端口、token 是否正确，或服务器是否在线'
                    : '网页加载失败：${e.description}');
            _toast(hint);
          }
        },
      ));

    if (_isVnc) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _startVnc());
    } else if (_isAndroid) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _startAndroid());
    } else {
      _load(_currentUrl);
    }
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
    if (_isVnc) {
      _loadVncPage(normalized);
      return;
    }
    if (_isAndroid) {
      _toast('安卓桌面模式下无需输入网址，直接操作桌面即可');
      return;
    }
    _currentUrl = normalized;
    _addr.text = normalized;
    _lastRequestUrl = _resolve(normalized);
    _controller.loadRequest(Uri.parse(_lastRequestUrl));
  }

  // ---------------------------------------------------------------- VNC 模式
  /// 进入 / 重新加载 noVNC 页面，并让远程浏览器打开指定网址
  Future<void> _loadVncPage(String userUrl) async {
    var normalized = userUrl.trim();
    if (normalized.isEmpty) normalized = widget.config.homeUrl;
    if (!normalized.contains('://')) normalized = 'https://$normalized';
    _currentUrl = normalized;
    _addr.text = normalized;
    if (!widget.config.configured) {
      _toast('请先在「设置」里填写服务器 IP');
      _setLoading(false);
      return;
    }
    setState(() => _loading = true);
    try {
      final res = await widget.api.vncOpen(normalized);
      final page = (res['page'] ?? '') as String;
      if (page.isEmpty) throw Exception('服务器未返回 VNC 页面地址');
      _lastRequestUrl = page;
      await _controller.loadRequest(Uri.parse(page));
    } catch (e) {
      _setLoading(false);
      _toast('无法连接服务器浏览器：$e');
    }
  }

  /// VNC 模式下地址栏导航：只让远程浏览器跳转，不重载 noVNC 页面
  Future<void> _vncNavigate(String userUrl) async {
    var normalized = userUrl.trim();
    if (normalized.isEmpty) return;
    if (!normalized.contains('://')) normalized = 'https://$normalized';
    _currentUrl = normalized;
    _addr.text = normalized;
    if (!widget.config.configured) {
      _toast('请先在「设置」里填写服务器 IP');
      return;
    }
    _setLoading(true);
    try {
      await widget.api.vncOpen(normalized);
    } catch (e) {
      _toast('远程浏览器打开失败：$e');
    }
    _setLoading(false);
  }

  /// 读取 WebView 当前真实网址（用户在页面里点链接跳转后，切到 VNC 模式时同步过去）
  Future<String> _syncWebViewUrl() async {
    try {
      final cur = await _controller.currentUrl();
      if (cur == null || cur.isEmpty) return _currentUrl;
      if (cur.startsWith(widget.config.baseUrl) && cur.contains('/proxy?')) {
        final u = Uri.parse(cur).queryParameters['u'];
        if (u != null && u.isNotEmpty) {
          final dec = utf8.decode(base64Url.decode(base64Url.normalize(u)));
          if (dec.startsWith('http')) {
            _currentUrl = dec;
            _addr.text = dec;
          }
        }
      } else if (cur.startsWith('http')) {
        _currentUrl = cur;
        _addr.text = cur;
      }
    } catch (_) {}
    return _currentUrl;
  }

  /// 读取远程浏览器当前网址（切回服务器渲染模式 / 下载时同步用）
  Future<String> _syncRemoteUrl() async {
    try {
      final cur = await widget.api.vncCurrent();
      if (cur != null && cur.isNotEmpty) {
        _currentUrl = cur;
        _addr.text = cur;
      }
    } catch (_) {}
    return _currentUrl;
  }

  /// 启动安卓桌面：确保 VM 运行，拿到带 token 的 WebSocket 地址
  Future<void> _startAndroid() async {
    if (!widget.config.configured) {
      _toast('请先在「设置」里填写服务器 IP');
      return;
    }
    setState(() {
      _loading = true;
      _androidStatus = '正在启动安卓虚拟机…';
    });
    try {
      await widget.api.androidStart();
      final st = await widget.api.androidStatus();
      if (st['ok'] != true) throw Exception(st['error'] ?? '状态读取失败');
      final ws = (st['wsUrl'] ?? '') as String;
      if (ws.isEmpty) throw Exception('服务器未返回 VNC 地址');
      if (!mounted) return;
      setState(() {
        _androidWsUrl = ws;
        _androidStatus = '';
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _androidStatus = '启动失败：$e';
      });
      _toast('安卓虚拟机启动失败：$e');
    }
  }

  /// 启动时已在 VNC 模式：远程还有网页就直接接上看，否则打开当前地址
  Future<void> _startVnc() async {
    if (!widget.config.configured) {
      _toast('请先在「设置」里填写服务器 IP');
      return;
    }
    setState(() => _loading = true);
    try {
      final st = await widget.api.vncStatus();
      final remote = (st['url'] ?? '') as String;
      final page = (st['page'] ?? '') as String;
      if (st['running'] == true &&
          remote.startsWith('http') &&
          page.startsWith('http')) {
        _currentUrl = remote;
        _addr.text = remote;
        _lastRequestUrl = page;
        await _controller.loadRequest(Uri.parse(page));
        return;
      }
    } catch (_) {}
    await _loadVncPage(_currentUrl);
  }

  Future<void> _vncAction(String action) async {
    try {
      await widget.api.vncAction(action);
      if (action == 'back' || action == 'forward') {
        await Future.delayed(const Duration(milliseconds: 900));
        await _syncRemoteUrl();
      }
    } catch (e) {
      _toast('远程浏览器操作失败：$e');
    }
  }

  // ---------------------------------------------------------------- 导航
  Future<void> _navigate() async {
    final text = _addr.text.trim();
    if (text.isEmpty) return;
    FocusScope.of(context).unfocus();
    if (_isVnc) {
      await _vncNavigate(text);
      return;
    }
    if (_isAndroid) return;
    _load(text);
  }

  /// 判断是否是视频页面/视频直链（VNC 切回时自动解析转码用）
  bool _looksLikeVideo(String raw) {
    final u = Uri.tryParse(raw.trim());
    if (u == null) return false;
    final host = u.host.toLowerCase();
    final path = u.path.toLowerCase();
    if (RegExp(r'\.(mp4|m4v|webm|mkv|mov|avi|flv|wmv|m3u8)$').hasMatch(path)) {
      return true;
    }
    const videoHosts = <String>[
      'youtube.com', 'youtu.be', 'bilibili.com', 'b23.tv', 'douyin.com',
      'tiktok.com', 'vimeo.com', 'twitter.com', 'x.com', 'weibo.com',
      'iqiyi.com', 'youku.com', 'mgtv.com', 'sohu.com', 'kuaishou.com',
    ];
    for (final h in videoHosts) {
      if (host == h || host.endsWith('.$h')) return true;
    }
    return false;
  }

  Future<void> _switchMode(NetMode mode) async {
    if (mode == widget.config.netMode) return;
    final prev = widget.config.netMode;
    FocusScope.of(context).unfocus();
    if (mode == NetMode.vnc) {
      final cur = await _syncWebViewUrl();
      if (!mounted) return;
      setState(() => widget.config.netMode = mode);
      widget.config.save();
      await _loadVncPage(cur);
      return;
    }
    if (mode == NetMode.android) {
      setState(() => widget.config.netMode = mode);
      widget.config.save();
      await _startAndroid();
      return;
    }
    setState(() {
      widget.config.netMode = mode;
      _loading = true;
    });
    widget.config.save();
    if (prev == NetMode.vnc) {
      // 从 VNC 切回：先向服务器读取远程浏览器当前网页，再用所选模式加载同一页
      await _syncRemoteUrl();
      // 纯静态渲染没有 JS，YouTube/B 站等视频页在服务器网络模式下无法播放；
      // 自动把当前视频交给服务器解析并转码，完成后在 App 本地播放器播放。
      if (_looksLikeVideo(_currentUrl)) {
        await widget.onVideoAutoSubmit(_currentUrl);
      }
    }
    if (!mounted) return;
    setState(() => _loading = false);
    _load(_currentUrl);
  }

  Future<void> _goBack() async {
    if (_isVnc) {
      await _vncAction('back');
    } else if (!_isAndroid) {
      await _controller.goBack();
    }
  }

  Future<void> _goForward() async {
    if (_isVnc) {
      await _vncAction('forward');
    } else if (!_isAndroid) {
      await _controller.goForward();
    }
  }

  void _reload() {
    if (_isVnc) {
      _vncAction('reload');
    } else if (_isAndroid) {
      _startAndroid();
    } else {
      _controller.reload();
    }
  }

  Future<void> _download(String kind) async {
    if (_isVnc) await _syncRemoteUrl();
    if (_isAndroid) { _toast('安卓桌面请直接在桌面里下载文件'); return; }
    widget.onDownloadRequest(_currentUrl, kind);
  }

  @override
  void dispose() {
    _addr.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isServer = widget.config.netMode == NetMode.server;
    final isVnc = widget.config.netMode == NetMode.vnc;
    final isAndroid = widget.config.netMode == NetMode.android;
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
            // 模式切换：本机网络 / 服务器网络 / VNC 模式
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
                          child: Text('本机网络', style: TextStyle(fontSize: 12)),
                        ),
                        NetMode.server: Padding(
                          padding: EdgeInsets.symmetric(vertical: 8),
                          child: Text('服务器网络', style: TextStyle(fontSize: 12)),
                        ),
                        NetMode.vnc: Padding(
                          padding: EdgeInsets.symmetric(vertical: 8),
                          child: Text('VNC', style: TextStyle(fontSize: 12)),
                        ),
                        NetMode.android: Padding(
                          padding: EdgeInsets.symmetric(vertical: 8),
                          child: Text('安卓桌面', style: TextStyle(fontSize: 12)),
                        ),
                      },
                    ),
                  ),
                ],
              ),
            ),
            if (isServer || isVnc || isAndroid)
              Padding(
                padding: const EdgeInsets.only(top: 6, left: 12, right: 12),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(isVnc ? Icons.cast_connected : (isAndroid ? Icons.android : Icons.cloud_done),
                        size: 14,
                        color: isVnc ? Colors.blue.shade700 : (isAndroid ? Colors.purple.shade700 : Colors.green.shade700)),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        isAndroid
                            ? '安卓桌面：服务器 KVM 虚拟机，4GB 运存，可安装 APK / root'
                            : (isVnc
                                ? 'VNC 模式：远程操作服务器上的真实浏览器，切回自动同步当前网页'
                                : '经服务器 ${widget.config.serverHost} 渲染（资源由服务器代理，省流量）'),
                        style: TextStyle(
                            fontSize: 12,
                            color: isVnc
                                ? Colors.blue.shade700
                                : (isAndroid ? Colors.purple.shade700 : Colors.green.shade700)),
                      ),
                    ),
                  ],
                ),
              ),
            if (_loading)
              Column(
                children: [
                  const LinearProgressIndicator(minHeight: 2),
                  if (isServer || isVnc || isAndroid)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Text(
                          isAndroid
                              ? (_androidStatus.isNotEmpty ? _androidStatus : '正在启动安卓虚拟机，首次约需 30 秒…')
                              : (isVnc ? '正在连接服务器浏览器…' : '服务器正在渲染页面，请稍候…'),
                          style: const TextStyle(fontSize: 11, color: Colors.grey)),
                    ),
                ],
              ),
            // 主体：安卓模式用原生 VNC 视图，其余用 WebView
            Expanded(
              child: isAndroid
                  ? (_androidWsUrl != null
                      ? VncView(wsUrl: _androidWsUrl!, title: '安卓桌面')
                      : Center(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (_androidStatus.isEmpty)
                                const CircularProgressIndicator(),
                              const SizedBox(height: 12),
                              Padding(
                                padding: const EdgeInsets.symmetric(horizontal: 24),
                                child: Text(
                                  _androidStatus.isEmpty ? '正在准备安卓桌面…' : _androidStatus,
                                  textAlign: TextAlign.center,
                                  style: const TextStyle(fontSize: 13, color: Colors.grey),
                                ),
                              ),
                              if (_androidStatus.isNotEmpty)
                                TextButton(onPressed: _startAndroid, child: const Text('重试')),
                            ],
                          ),
                        ))
                  : WebViewWidget(controller: _controller),
            ),
            // 底部工具栏
            BottomAppBar(
              height: 56,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceAround,
                children: [
                  if (!isAndroid)
                  IconButton(
                    icon: const Icon(Icons.arrow_back),
                    onPressed: (isVnc || _canGoBack) ? _goBack : null,
                    tooltip: '后退',
                  ),
                  if (!isAndroid)
                  IconButton(
                    icon: const Icon(Icons.arrow_forward),
                    onPressed: (isVnc || _canGoForward) ? _goForward : null,
                    tooltip: '前进',
                  ),
                  if (!isAndroid)
                  IconButton(
                    icon: const Icon(Icons.refresh),
                    onPressed: _reload,
                    tooltip: '刷新',
                  ),
                  if (!isAndroid)
                  IconButton(
                    icon: const Icon(Icons.video_file),
                    onPressed: () => _download('video'),
                    tooltip: '用服务器下载此视频',
                  ),
                  if (!isAndroid)
                  IconButton(
                    icon: const Icon(Icons.file_download),
                    onPressed: () => _download('file'),
                    tooltip: '用服务器下载此文件',
                  ),
                  if (isAndroid)
                    const Padding(
                      padding: EdgeInsets.symmetric(horizontal: 16),
                      child: Text('在桌面中直接操作 · 顶部有键盘/Home/返回键',
                          style: TextStyle(fontSize: 12, color: Colors.grey)),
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
