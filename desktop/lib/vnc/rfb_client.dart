import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'rfb_decoder.dart';

/// 原生 RFB 3.8 客户端（速度优化版）：通过 WebSocket（websockify）直连服务器上的安卓桌面。
///
/// 关键优化与修复：
///  - 优先 Hextile(5) 编码：实测整屏（静态桌面）可从 Raw 3MB 压缩到几 KB（>100 倍）；
///    严格按 RFC 6143 §7.7.4 解码（见 [RfbFrameDecoder]）。
///  - 修复 ServerInit 解析：固定 24 字节段已含 name-length（字节 20..23），
///    旧实现多读 4 字节会把桌面名 "QEMU" 当成长度（约 1.36GB）导致永久卡在连接。
///  - 像素格式固定 32bpp little-endian R0/G8/B16，字节即 R,G,B,X，直接拷贝。
class RfbClient {
  final String wsUrl;
  final void Function(int w, int h, Uint8List rgba) onFrame;
  final void Function(String msg)? onStatus;

  RfbClient({required this.wsUrl, required this.onFrame, this.onStatus});

  WebSocket? _ws;
  StreamSubscription<dynamic>? _sub;
  bool _closed = false;

  final _buf = <int>[];
  final List<_ReadReq> _pendingReads = [];

  int _width = 0;
  int _height = 0;
  RfbFrameDecoder? _decoder;

  static const _encRaw = 0;
  static const _encCopyRect = 1;
  static const _encHextile = 5;

  void _status(String m) => onStatus?.call(m);

  Future<void> connect() async {
    _status('连接远程桌面…');
    _ws = await WebSocket.connect(wsUrl,
        headers: const {'Origin': 'http://localhost'});
    _sub = _ws!.listen(_onData, onError: (e) {
      if (!_closed) _status('连接错误：$e');
    }, onDone: () {
      if (!_closed) _status('连接已断开');
    });

    // 版本握手
    final ver = String.fromCharCodes(await _readN(12));
    if (!ver.startsWith('RFB 00')) throw Exception('不是 VNC 服务：$ver');
    _sendAscii('RFB 003.008\n');

    // 安全类型
    final nTypes = (await _readN(1))[0];
    if (nTypes == 0) {
      final len = _be32(await _readN(4), 0);
      final reason = utf8.decode(await _readN(len));
      throw Exception('VNC 拒绝连接：$reason');
    }
    final types = await _readN(nTypes);
    if (types.contains(1)) {
      // None 认证
    } else if (types.contains(2)) {
      throw Exception('远程桌面要求 VNC 密码，请检查服务端配置');
    } else {
      throw Exception('不支持的 VNC 安全类型：$types');
    }
    _sendBytes([1]);
    if (_be32(await _readN(4), 0) != 0) throw Exception('VNC 认证失败');

    // ClientInit（共享桌面）
    _sendBytes([1]);

    // ServerInit：固定 24 字节 = width2 + height2 + pixelFormat16 + nameLength4
    final si = await _readN(24);
    _width = (si[0] << 8) | si[1];
    _height = (si[2] << 8) | si[3];
    final nameLen = _be32(si, 20); // ← 名称长度就在第 20..23 字节
    if (nameLen > 0) await _readN(nameLen); // 读掉桌面名（如 "QEMU"）

    _decoder = RfbFrameDecoder(_width, _height);
    _status('已连接 ${_width}x$_height');

    // 请求 32bpp little-endian R0/G8/B16（线上字节即 R,G,B,X）
    _sendPixelFormat();
    // 编码优先级：Hextile > CopyRect > Raw
    _sendBytes([
      2, 0, 0, 3,
      0, 0, 0, _encHextile,
      0, 0, 0, _encCopyRect,
      0, 0, 0, _encRaw,
    ]);
    requestFrame(full: true);
  }

  void _sendPixelFormat() {
    final p = Uint8List(20);
    p[0] = 0;
    p[4] = 32; p[5] = 24; p[6] = 0; p[7] = 1;
    p[9] = 255; p[11] = 255; p[13] = 255;
    p[14] = 0; p[15] = 8; p[16] = 16;
    _sendBytes(p);
  }

  void requestFrame({bool full = false}) {
    if (_closed) return;
    final m = Uint8List(10);
    m[0] = 3;
    m[1] = full ? 0 : 1;
    m[6] = (_width >> 8) & 0xff; m[7] = _width & 0xff;
    m[8] = (_height >> 8) & 0xff; m[9] = _height & 0xff;
    _sendBytes(m);
  }

  void sendPointer(int x, int y, int buttonMask) {
    if (_closed) return;
    _sendBytes([
      5,
      buttonMask & 0xff,
      (x >> 8) & 0xff, x & 0xff,
      (y >> 8) & 0xff, y & 0xff,
    ]);
  }

  void sendKey(int keysym, bool down) {
    if (_closed) return;
    _sendBytes([
      4,
      down ? 1 : 0, 0, 0,
      (keysym >> 24) & 0xff, (keysym >> 16) & 0xff,
      (keysym >> 8) & 0xff, keysym & 0xff,
    ]);
  }

  void sendText(String text) {
    for (final r in text.runes) {
      int ks;
      if (r >= 0x20 && r <= 0x7e) {
        ks = r;
      } else if (r == 10) {
        ks = 0xff0d;
      } else {
        ks = 0x01000000 + r;
      }
      sendKey(ks, true);
      sendKey(ks, false);
    }
  }

  void close() {
    _closed = true;
    _sub?.cancel();
    _ws?.close();
  }

  void _sendAscii(String s) => _sendBytes(utf8.encode(s));
  void _sendBytes(List<int> b) {
    if (_closed || _ws == null) return;
    try {
      _ws!.add(b);
    } catch (_) {}
  }

  void _onData(dynamic data) {
    _buf.addAll(data as List<int>);
    _pumpReads();
    // 握手阶段（ServerInit 的桌面名等）只交给 _readN 顺序读取；
    // 若此刻提前进入更新解析，会把多到达的桌面名字节当成消息类型吞掉，导致永久等待。
    if (_decoder == null) return;
    while (!_closed) {
      if (_buf.isEmpty) return;
      final type = _buf[0];
      if (type == 0) {
        final dec = _decoder;
        if (dec == null) return;
        final consumed = dec.decodeUpdate(_buf);
        if (consumed == 0) return; // 数据不足，等下次
        if (consumed < 0) {
          _status('收到不支持的编码，请检查服务端');
          close();
          return;
        }
        _buf.removeRange(0, consumed);
        onFrame(_width, _height, dec.rgba);
        requestFrame(full: false);
      } else if (type == 1) {
        if (_buf.length < 6) return;
        final n = (_buf[4] << 8) | _buf[5];
        final need = 6 + n * 6;
        if (_buf.length < need) return;
        _buf.removeRange(0, need);
      } else if (type == 2) {
        _buf.removeRange(0, 1);
      } else if (type == 3) {
        if (_buf.length < 8) return;
        final need = 8 + _be32(_buf, 4);
        if (_buf.length < need) return;
        _buf.removeRange(0, need);
      } else {
        _buf.removeRange(0, 1);
      }
    }
  }

  Future<Uint8List> _readN(int n) async {
    final c = Completer<Uint8List>();
    _pendingReads.add(_ReadReq(n, c));
    _pumpReads();
    return c.future;
  }

  void _pumpReads() {
    while (_pendingReads.isNotEmpty && _buf.length >= _pendingReads.first.n) {
      final req = _pendingReads.removeAt(0);
      final c = req.c;
      c.complete(Uint8List.fromList(_buf.sublist(0, req.n)));
      _buf.removeRange(0, req.n);
    }
  }

  int _be32(List<int> b, int o) =>
      (b[o] << 24) | (b[o + 1] << 16) | (b[o + 2] << 8) | b[o + 3];
}

class _ReadReq {
  final int n;
  final Completer<Uint8List> c;
  _ReadReq(this.n, this.c);
}
