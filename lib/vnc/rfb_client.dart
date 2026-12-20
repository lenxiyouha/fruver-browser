import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

/// 原生 RFB 3.8 客户端：通过 WebSocket（websockify）直连服务器上的安卓桌面。
///
/// 设计要点：
///  - 传输走 ws://host:8899/android-ws?token=xxx，由 nginx 做 token 鉴权，
///    VNC 本身用 None 认证（密码不落地，更安全）。
///  - 只实现手机够用的 Raw/CopyRect 编码，兼容 Android-x86 的 x11vnc。
///  - 收到帧更新后把整帧 RGBA 通过 [onFrame] 回调交给上层绘制。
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
  int _bpp = 4;
  int _redShift = 0, _greenShift = 8, _blueShift = 16;
  late Uint8List _fb;

  static const _encRaw = 0;
  static const _encCopyRect = 1;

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
      final len = _be32(await _readN(4));
      final reason = utf8.decode(await _readN(len));
      throw Exception('VNC 拒绝连接：$reason');
    }
    final types = await _readN(nTypes);
    int secType;
    if (types.contains(1)) {
      secType = 1;
    } else if (types.contains(2)) {
      secType = 2; // 若服务端要求密码，这里无法提供，明确报错
      throw Exception('远程桌面要求 VNC 密码，请检查服务端配置');
    } else {
      throw Exception('不支持的 VNC 安全类型：$types');
    }
    _sendBytes([secType]);
    if (_be32(await _readN(4)) != 0) throw Exception('VNC 认证失败');

    // ClientInit
    _sendBytes([1]);

    // ServerInit
    final si = await _readN(24);
    _width = _be16(si, 0);
    _height = _be16(si, 2);
    _bpp = si[4];
    final nameLen = _be32(await _readN(4));
    await _readN(nameLen);
    _fb = Uint8List(_width * _height * 4);
    _status('已连接 ${_width}x$_height');

    // 像素格式：32bpp, depth24, little-endian, true-color, RGB shift 0/8/16
    _sendPixelFormat();
    // 编码：Raw + CopyRect
    _sendBytes([2, 0, 0, 2, 0, 0, 0, _encRaw, 0, 0, 0, _encCopyRect]);
    requestFrame(full: true);
  }

  void _sendPixelFormat() {
    final p = Uint8List(20);
    p[0] = 0;
    p[4] = 32; p[5] = 24; p[6] = 0; p[7] = 1;
    p[9] = 255; p[11] = 255; p[13] = 255;
    p[14] = 0; p[15] = 8; p[16] = 16;
    _sendBytes(p);
    _redShift = 0; _greenShift = 8; _blueShift = 16;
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
      if (r >= 0x20 && r <= 0x7e) ks = r;
      else if (r == 10) ks = 0xff0d;
      else ks = 0x01000000 + r;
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
    while (!_closed) {
      if (_buf.isEmpty) return;
      final type = _buf[0];
      if (type == 0) {
        if (_buf.length < 4) return;
        final nRect = (_buf[2] << 8) | _buf[3];
        int need = 4;
        bool unknown = false;
        for (int i = 0; i < nRect; i++) {
          if (_buf.length < need + 12) return;
          final w = (_buf[need + 4] << 8) | _buf[need + 5];
          final h = (_buf[need + 6] << 8) | _buf[need + 7];
          final enc = _be32At(need + 8);
          need += 12;
          if (enc == _encRaw) need += w * h * _bpp;
          else if (enc == _encCopyRect) need += 4;
          else { unknown = true; break; }
          if (_buf.length < need) return;
        }
        if (unknown) { _buf.removeRange(0, need); return; }
        final pkt = Uint8List.fromList(_buf.sublist(0, need));
        _buf.removeRange(0, need);
        _applyFrameUpdate(pkt, nRect);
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
        final need = 8 + _be32At(4);
        if (_buf.length < need) return;
        _buf.removeRange(0, need);
      } else {
        _buf.removeRange(0, 1);
      }
    }
  }

  void _applyFrameUpdate(Uint8List pkt, int nRect) {
    int off = 4;
    for (int i = 0; i < nRect; i++) {
      final x = (pkt[off] << 8) | pkt[off + 1];
      final y = (pkt[off + 2] << 8) | pkt[off + 3];
      final w = (pkt[off + 4] << 8) | pkt[off + 5];
      final h = (pkt[off + 6] << 8) | pkt[off + 7];
      final enc = _be32AtIn(pkt, off + 8);
      off += 12;
      if (enc == _encRaw) {
        for (int row = 0; row < h; row++) {
          final dy = y + row;
          if (dy < 0 || dy >= _height) continue;
          final src = off + row * w * _bpp;
          for (int col = 0; col < w; col++) {
            final dx = x + col;
            if (dx < 0 || dx >= _width) continue;
            final s = src + col * _bpp;
            final d = (dy * _width + dx) * 4;
            _fb[d] = pkt[s + _redShift ~/ 8];
            _fb[d + 1] = pkt[s + _greenShift ~/ 8];
            _fb[d + 2] = pkt[s + _blueShift ~/ 8];
            _fb[d + 3] = 255;
          }
        }
        off += w * h * _bpp;
      } else if (enc == _encCopyRect) {
        final sx = (pkt[off] << 8) | pkt[off + 1];
        final sy = (pkt[off + 2] << 8) | pkt[off + 3];
        off += 4;
        for (int row = 0; row < h; row++) {
          final sy2 = sy + row, dy2 = y + row;
          if (sy2 < 0 || sy2 >= _height || dy2 < 0 || dy2 >= _height) continue;
          for (int col = 0; col < w; col++) {
            final sx2 = sx + col, dx2 = x + col;
            if (sx2 < 0 || sx2 >= _width || dx2 < 0 || dx2 >= _width) continue;
            final s = (sy2 * _width + sx2) * 4;
            final d = (dy2 * _width + dx2) * 4;
            _fb[d] = _fb[s]; _fb[d + 1] = _fb[s + 1];
            _fb[d + 2] = _fb[s + 2]; _fb[d + 3] = 255;
          }
        }
      }
    }
    onFrame(_width, _height, _fb);
    requestFrame(full: false);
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
      final n = req.n;
      final c = req.c;
      c.complete(Uint8List.fromList(_buf.sublist(0, n)));
      _buf.removeRange(0, n);
    }
  }

  int _be16(List<int> b, int o) => (b[o] << 8) | b[o + 1];
  int _be32(List<int> b) => (b[0] << 24) | (b[1] << 16) | (b[2] << 8) | b[3];
  int _be32At(int o) => _be32AtIn(_buf, o);
  int _be32AtIn(List<int> b, int o) =>
      (b[o] << 24) | (b[o + 1] << 16) | (b[o + 2] << 8) | b[o + 3];
}

/// 一次待读取请求（避免 records 语法，兼容旧 Dart SDK）。
class _ReadReq {
  final int n;
  final Completer<Uint8List> c;
  _ReadReq(this.n, this.c);
}
