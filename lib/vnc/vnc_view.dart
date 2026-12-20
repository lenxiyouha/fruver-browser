import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'rfb_client.dart';

/// 原生 VNC 桌面视图：绘制 RFB 帧缓冲，并把触摸映射为鼠标/键盘事件。
class VncView extends StatefulWidget {
  final String wsUrl;
  final String title;
  const VncView({super.key, required this.wsUrl, required this.title});

  @override
  State<VncView> createState() => _VncViewState();
}

class _VncViewState extends State<VncView> {
  RfbClient? _client;
  ui.Image? _image;
  int _fw = 0, _fh = 0;
  String _status = '正在连接…';
  bool _connected = false;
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
      },
    );
    _client = c;
    try {
      await c.connect();
      if (mounted) setState(() => _connected = true);
      // 连接后聚焦隐藏输入框，方便物理键盘/系统键盘输入
      _kbdFocus.requestFocus();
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
    setState(() {
      _fw = w;
      _fh = h;
      _image = img;
    });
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
    // 画面按 contain 居中，计算缩放与偏移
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

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        GestureDetector(
          onTapDown: _tapDown,
          onTapUp: _tapUp,
          onPanUpdate: (d) {
            // 拖动 = 按下并移动（滚动效果）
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
                        _connected ? '安卓桌面已连接' : _status,
                        style: const TextStyle(
                            color: Colors.white, fontSize: 12),
                      ),
                    ],
                  ),
                ),
                const Spacer(),
                _toolBtn(Icons.keyboard, '键盘', () => _kbdFocus.requestFocus()),
                _toolBtn(Icons.refresh, '重连', _connect),
                _toolBtn(Icons.arrow_back, '返回键',
                    () => _client?.sendKey(0xff0b, true)),
                _toolBtn(Icons.home, 'Home',
                    () => _client?.sendKey(0xff50, true)),
              ],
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
