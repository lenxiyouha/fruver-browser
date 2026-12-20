import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'rfb_client.dart';

/// 原生 VNC 桌面视图：绘制 RFB 帧缓冲，并把触摸映射为鼠标/键盘事件。
class VncView extends StatefulWidget {
  final String wsUrl;
  final VoidCallback? onDisconnect;
  const VncView({super.key, required this.wsUrl, this.onDisconnect});

  @override
  State<VncView> createState() => _VncViewState();
}

class _VncViewState extends State<VncView> {
  RfbClient? _client;
  ui.Image? _image;
  int _fw = 0, _fh = 0;
  String _status = '正在连接…';
  bool _connected = false;
  bool _showTools = true;
  final TextEditingController _kbd = TextEditingController();
  final FocusNode _kbdFocus = FocusNode();

  @override
  void initState() {
    super.initState();
    _connect();
  }

  Future<void> _connect() async {
    _client?.close();
    final c = RfbClient(
      wsUrl: widget.wsUrl,
      onFrame: (w, h, rgba) => _onFrame(w, h, rgba),
      onStatus: (m) {
        if (mounted) setState(() => _status = m);
        if (m == '连接已断开' && mounted) {
          setState(() => _connected = false);
        }
      },
    );
    _client = c;
    try {
      await c.connect();
      if (mounted) {
        setState(() => _connected = true);
        _kbdFocus.requestFocus();
      }
    } catch (e) {
      if (mounted) setState(() => _status = '连接失败：$e');
    }
  }

  Future<void> _onFrame(int w, int h, Uint8List rgba) async {
    final completer = Completer<ui.Image>();
    ui.decodeImageFromPixels(
      rgba, w, h, ui.PixelFormat.rgba8888,
      (image) => completer.complete(image),
    );
    final img = await completer.future;
    if (!mounted) return;
    if (_image != null) _image!.dispose();
    if (mounted) {
      setState(() {
        _fw = w;
        _fh = h;
        _image = img;
      });
    }
  }

  @override
  void dispose() {
    _client?.close();
    _image?.dispose();
    _kbd.dispose();
    _kbdFocus.dispose();
    super.dispose();
  }

  Offset _toRemote(Offset local, Size box) {
    if (_fw == 0 || _fh == 0) return Offset.zero;
    final scale = box.width / _fw < box.height / _fh
        ? box.width / _fw
        : box.height / _fh;
    final dispW = _fw * scale;
    final dispH = _fh * scale;
    final offX = (box.width - dispW) / 2;
    final offY = (box.height - dispH) / 2;
    final x = ((local.dx - offX) / scale).clamp(0, _fw - 1);
    final y = ((local.dy - offY) / scale).clamp(0, _fh - 1);
    return Offset(x.toDouble(), y.toDouble());
  }

  void _tapDown(TapDownDetails d) {
    _kbdFocus.requestFocus();
    final box = (context.findRenderObject() as RenderBox).size;
    final p = _toRemote(d.localPosition, box);
    _client?.sendPointer(p.dx.toInt(), p.dy.toInt(), 1);
  }

  void _tapUp(TapUpDetails d) {
    final box = (context.findRenderObject() as RenderBox).size;
    final p = _toRemote(d.localPosition, box);
    _client?.sendPointer(p.dx.toInt(), p.dy.toInt(), 0);
  }

  void _key(int keysym) {
    _client?.sendKey(keysym, true);
    _client?.sendKey(keysym, false);
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        GestureDetector(
          onTapDown: _tapDown,
          onTapUp: _tapUp,
          onTapCancel: () => _client?.sendPointer(0, 0, 0),
          onPanUpdate: (d) {
            final box = (context.findRenderObject() as RenderBox).size;
            final p = _toRemote(d.localPosition, box);
            _client?.sendPointer(p.dx.toInt(), p.dy.toInt(), 1);
          },
          onPanEnd: (_) => _client?.sendPointer(0, 0, 0),
          child: Container(
            color: Colors.black,
            width: double.infinity,
            height: double.infinity,
            child: _image == null
                ? Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const CircularProgressIndicator(),
                        const SizedBox(height: 14),
                        Text(_status,
                            style: const TextStyle(
                                color: Colors.white70, fontSize: 13)),
                        if (_status.contains('失败'))
                          TextButton(
                            onPressed: _connect,
                            child: const Text('重试'),
                          ),
                      ],
                    ),
                  )
                : CustomPaint(
                    painter: _FramePainter(_image!, _fw, _fh),
                    size: Size.infinite,
                  ),
          ),
        ),
        // 隐藏输入框：调出系统键盘并把输入发给远程安卓
        Positioned(
          bottom: 0,
          left: 0,
          right: 0,
          child: SizedBox(
            height: 1,
            child: TextField(
              controller: _kbd,
              focusNode: _kbdFocus,
              autofocus: false,
              onChanged: (text) {
                if (text.isNotEmpty) {
                  _client?.sendText(text);
                  _kbd.clear();
                }
              },
              decoration: const InputDecoration(
                border: InputBorder.none,
                hintText: '',
              ),
              style: const TextStyle(fontSize: 1, color: Colors.transparent),
            ),
          ),
        ),
        // 顶部状态条 + 工具栏
        SafeArea(
          child: AnimatedOpacity(
            opacity: _showTools ? 1 : 0,
            duration: const Duration(milliseconds: 200),
            child: Padding(
              padding: const EdgeInsets.all(8),
              child: Row(
                children: [
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                    decoration: BoxDecoration(
                      color: Colors.black54,
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          _connected ? Icons.circle : Icons.circle_outlined,
                          size: 10,
                          color: _connected ? Colors.green : Colors.orange,
                        ),
                        const SizedBox(width: 6),
                        Text(
                          _connected ? '已连接' : _status,
                          style: const TextStyle(
                              color: Colors.white, fontSize: 12),
                        ),
                      ],
                    ),
                  ),
                  const Spacer(),
                  _toolBtn(Icons.keyboard, '键盘', () => _kbdFocus.requestFocus()),
                  _toolBtn(Icons.arrow_back, '返回', () => _key(0xff0b)),
                  _toolBtn(Icons.home, 'Home', () => _key(0xff50)),
                  _toolBtn(Icons.apps, '最近任务', () => _key(0xff61)),
                  _toolBtn(Icons.refresh, '重连', _connect),
                  _toolBtn(Icons.settings, '设置',
                      () => widget.onDisconnect?.call()),
                ],
              ),
            ),
          ),
        ),
        // 底部显示/隐藏工具栏按钮
        Positioned(
          bottom: 16,
          right: 16,
          child: GestureDetector(
            onTap: () => setState(() => _showTools = !_showTools),
            child: Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: Colors.black45,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Icon(
                _showTools ? Icons.expand_more : Icons.expand_less,
                color: Colors.white,
                size: 20,
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _toolBtn(IconData icon, String tip, VoidCallback onTap) {
    return Padding(
      padding: const EdgeInsets.only(left: 4),
      child: Material(
        color: Colors.black54,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        child: IconButton(
          icon: Icon(icon, color: Colors.white, size: 20),
          tooltip: tip,
          onPressed: onTap,
          constraints: const BoxConstraints.tightFor(width: 40, height: 40),
        ),
      ),
    );
  }
}

class _FramePainter extends CustomPainter {
  final ui.Image img;
  final int fw, fh;
  _FramePainter(this.img, this.fw, this.fh);

  @override
  void paint(Canvas canvas, Size size) {
    final scale = size.width / fw < size.height / fh
        ? size.width / fw
        : size.height / fh;
    final w = fw * scale;
    final h = fh * scale;
    final x = (size.width - w) / 2;
    final y = (size.height - h) / 2;
    canvas.drawImageRect(
      img,
      Rect.fromLTWH(0, 0, fw.toDouble(), fh.toDouble()),
      Rect.fromLTWH(x, y, w, h),
      Paint()..filterQuality = FilterQuality.low,
    );
  }

  @override
  bool shouldRepaint(covariant _FramePainter old) =>
      old.img != img || old.fw != fw || old.fh != fh;
}
