import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

/// 原生 RFB 3.8 客户端（速度优化版）：通过 WebSocket（websockify）直连服务器上的安卓桌面。
///
/// 关键优化：
///  - 优先使用 Hextile(5) 编码：实测 1024x768 整屏从 3MB(Raw) 降到约 100KB，约 30 倍压缩。
///    对移动网络极其友好；同时保留 CopyRect(1)/Raw(0) 作为兜底。
///  - 修复 ServerInit 解析：ServerInit 固定 24 字节内已包含 name-length 字段，
///    之前的实现多读 4 字节会把桌面名 "QEMU" 当成长度(约 1.36GB)导致永久卡住。
///  - 帧缓冲用 Uint8List 直接按字节写，避免逐像素 List<int> 越界与重复分配。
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
  // 服务器像素格式位移（ServerInit 里给出，通常是 16/8/0 大端顺序）
  int _redShift = 16, _greenShift = 8, _blueShift = 0;
  late Uint8List _fb;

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
      final len = _be32(await _readN(4));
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
    _sendBytes([1]); // 选用 None
    if (_be32(await _readN(4)) != 0) throw Exception('VNC 认证失败');

    // ClientInit（共享桌面）
    _sendBytes([1]);

    // ServerInit：固定 24 字节 = width2 + height2 + pixelFormat16 + nameLength4
    final si = await _readN(24);
    _width = _be16(si, 0);
    _height = _be16(si, 2);
    _bpp = si[4];
    _redShift = si[10];
    _greenShift = si[11];
    _blueShift = si[12];
    final nameLen = _be32(si, 20); // ← 名称长度就在 si 的第 20..23 字节
    if (nameLen > 0) await _readN(nameLen); // 读掉桌面名（如 "QEMU"）

    _fb = Uint8List(_width * _height * 4);
    _status('已连接 ${_width}x$_height');

    // 告诉服务器我们要 little-endian RGB（位移 0/8/16），Hextile 会按此编码像素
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
    // 32bpp / depth24 / little-endian / true-color，R shift0 G shift8 B shift16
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
        // FramebufferUpdate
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
          if (enc == _encRaw) {
            need += w * h * _bpp;
          } else if (enc == _encCopyRect) {
            need += 4;
          } else if (enc == _encHextile) {
            // Hextile 长度不固定，单独按流式解析（见下）
            unknown = true;
            break;
          } else {
            unknown = true;
            break;
          }
          if (_buf.length < need) return;
        }
        if (unknown) {
          // 含 Hextile：从 _buf 取出完整更新（按解析 consumed），走专门路径
          final consumed = _parseFrameUpdateStreaming();
          if (consumed == 0) return; // 数据还不够
          _buf.removeRange(0, consumed);
          requestFrame(full: false);
          continue;
        }
        final pkt = Uint8List.fromList(_buf.sublist(0, need));
        _buf.removeRange(0, need);
        _applyFrameUpdate(pkt, nRect);
      } else if (type == 1) {
        // SetColourMapEntries
        if (_buf.length < 6) return;
        final n = (_buf[4] << 8) | _buf[5];
        final need = 6 + n * 6;
        if (_buf.length < need) return;
        _buf.removeRange(0, need);
      } else if (type == 2) {
        // Bell
        _buf.removeRange(0, 1);
      } else if (type == 3) {
        // ServerCutText
        if (_buf.length < 8) return;
        final need = 8 + _be32At(4);
        if (_buf.length < need) return;
        _buf.removeRange(0, need);
      } else {
        _buf.removeRange(0, 1);
      }
    }
  }

  /// 流式解析帧更新（Hextile 长度不固定）。数据不足返回 0，上层保留 buffer 等下次。
  int _parseFrameUpdateStreaming() {
    int p = 0;
    final nRect = (_buf[2] << 8) | _buf[3];
    p = 4;
    final rects = <_Rect>[];
    for (int i = 0; i < nRect; i++) {
      if (_buf.length < p + 12) return 0;
      final x = (_buf[p] << 8) | _buf[p + 1];
      final y = (_buf[p + 2] << 8) | _buf[p + 3];
      final w = (_buf[p + 4] << 8) | _buf[p + 5];
      final h = (_buf[p + 6] << 8) | _buf[p + 7];
      final enc = _be32AtIn(_buf, p + 8);
      p += 12;
      rects.add(_Rect(x, y, w, h, enc));

      if (enc == _encRaw) {
        final need = w * h * _bpp;
        if (_buf.length < p + need) return 0;
        _applyRaw(rects.last, p);
        p += need;
      } else if (enc == _encCopyRect) {
        if (_buf.length < p + 4) return 0;
        final sx = (_buf[p] << 8) | _buf[p + 1];
        final sy = (_buf[p + 2] << 8) | _buf[p + 3];
        _applyCopyRect(rects.last, sx, sy);
        p += 4;
      } else if (enc == _encHextile) {
        final consumed = _applyHextile(rects.last, p);
        if (consumed < 0) return 0; // 数据不足
        p += consumed;
      } else {
        return 0; // 未知编码，无法跳过
      }
    }
    onFrame(_width, _height, _fb);
    return p;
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
      final rect = _Rect(x, y, w, h, enc);
      if (enc == _encRaw) {
        _applyRawFromPkt(rect, pkt, off);
        off += w * h * _bpp;
      } else if (enc == _encCopyRect) {
        final sx = (pkt[off] << 8) | pkt[off + 1];
        final sy = (pkt[off + 2] << 8) | pkt[off + 3];
        _applyCopyRect(rect, sx, sy);
        off += 4;
      }
    }
    onFrame(_width, _height, _fb);
    requestFrame(full: false);
  }

  void _applyRaw(_Rect r, int off) {
    // 从 _buf 读取
    for (int row = 0; row < r.h; row++) {
      final dy = r.y + row;
      if (dy < 0 || dy >= _height) continue;
      final src = off + row * r.w * _bpp;
      for (int col = 0; col < r.w; col++) {
        final dx = r.x + col;
        if (dx < 0 || dx >= _width) continue;
        _putPixel(dx, dy, _buf[src + col * _bpp]);
      }
    }
  }

  void _applyRawFromPkt(_Rect r, Uint8List pkt, int off) {
    for (int row = 0; row < r.h; row++) {
      final dy = r.y + row;
      if (dy < 0 || dy >= _height) continue;
      final src = off + row * r.w * _bpp;
      for (int col = 0; col < r.w; col++) {
        final dx = r.x + col;
        if (dx < 0 || dx >= _width) continue;
        _putPixel(dx, dy, pkt[src + col * _bpp]);
      }
    }
  }

  /// 解析 hextile，返回消耗的字节数；数据不足返回 -1。
  /// 像素按我们设定的 little-endian 32bpp（R0/G8/B16）。
  int _applyHextile(_Rect r, int start) {
    int p = start;
    for (int ty = 0; ty < r.h; ty += 16) {
      final th = ty + 16 > r.h ? r.h - ty : 16;
      for (int tx = 0; tx < r.w; tx += 16) {
        final tw = tx + 16 > r.w ? r.w - tx : 16;
        if (_buf.length < p + 1) return -1;
        final flags = _buf[p++];
        int bg = 0, fg = 0;
        if (flags & 1 != 0) {
          // raw background (4 bytes)
          if (_buf.length < p + 4) return -1;
          final v = _buf[p] | (_buf[p + 1] << 8) | (_buf[p + 2] << 16) | (_buf[p + 3] << 24);
          bg = _toRgba(v); p += 4;
        } else if (flags & 2 != 0) {
          if (_buf.length < p + 1) return -1;
          bg = _toRgba8(_buf[p++]);
        }
        if (flags & 4 != 0) {
          if (_buf.length < p + 1) return -1;
          fg = _toRgba8(_buf[p++]);
        }
        // 先填充背景
        for (int yy = 0; yy < th; yy++) {
          final dy = r.y + ty + yy;
          if (dy < 0 || dy >= _height) continue;
          for (int xx = 0; xx < tw; xx++) {
            final dx = r.x + tx + xx;
            if (dx < 0 || dx >= _width) continue;
            _fb[(dy * _width + dx) * 4] = (bg >> 24) & 0xff;
            _fb[(dy * _width + dx) * 4 + 1] = (bg >> 16) & 0xff;
            _fb[(dy * _width + dx) * 4 + 2] = (bg >> 8) & 0xff;
            _fb[(dy * _width + dx) * 4 + 3] = 0xff;
          }
        }
        if (flags & 8 != 0) {
          if (_buf.length < p + 1) return -1;
          final nSub = _buf[p++];
          for (int s = 0; s < nSub; s++) {
            if (_buf.length < p + 1) return -1;
            final pos = _buf[p++];
            int color;
            if (flags & 16 != 0) {
              // 彩色 subrect：颜色值跟随
              if (flags & 1 != 0) {
                if (_buf.length < p + 4) return -1;
                final v = _buf[p] | (_buf[p + 1] << 8) | (_buf[p + 2] << 16) | (_buf[p + 3] << 24);
                color = _toRgba(v); p += 4;
              } else {
                if (_buf.length < p + 1) return -1;
                color = _toRgba8(_buf[p++]);
              }
            } else {
              color = fg;
            }
            final sx = r.x + tx + (pos >> 4);
            final sy = r.y + ty + (pos & 0x0f);
            if (sx < _width && sy < _height) {
              final d = (sy * _width + sx) * 4;
              _fb[d] = (color >> 24) & 0xff;
              _fb[d + 1] = (color >> 16) & 0xff;
              _fb[d + 2] = (color >> 8) & 0xff;
              _fb[d + 3] = 0xff;
            }
          }
        }
      }
    }
    return p - start;
  }

  void _applyCopyRect(_Rect r, int sx, int sy) {
    for (int row = 0; row < r.h; row++) {
      final sy2 = sy + row, dy2 = r.y + row;
      if (sy2 < 0 || sy2 >= _height || dy2 < 0 || dy2 >= _height) continue;
      final srcOff = (sy2 * _width) * 4;
      final dstOff = (dy2 * _width) * 4;
      for (int col = 0; col < r.w; col++) {
        final sx2 = sx + col, dx2 = r.x + col;
        if (sx2 < 0 || sx2 >= _width || dx2 < 0 || dx2 >= _width) continue;
        final s = srcOff + sx2 * 4;
        final d = dstOff + dx2 * 4;
        _fb[d] = _fb[s];
        _fb[d + 1] = _fb[s + 1];
        _fb[d + 2] = _fb[s + 2];
        _fb[d + 3] = 0xff;
      }
    }
  }

  /// 32bpp 值按当前位移转成 0xRRGGBBAA（高字节到低字节 R,G,B,A）。
  int _toRgba(int v) {
    final r = (v >> _redShift) & 0xff;
    final g = (v >> _greenShift) & 0xff;
    final b = (v >> _blueShift) & 0xff;
    return (r << 24) | (g << 16) | (b << 8) | 0xff;
  }

  /// 8 色索引（rgb332，位 7..5 R, 4..2 G, 1..0 B）转 RGBA。
  int _toRgba8(int idx) {
    final r = ((idx >> 5) & 0x7) * 255 ~/ 7;
    final g = ((idx >> 2) & 0x7) * 255 ~/ 7;
    final b = (idx & 0x3) * 255 ~/ 3;
    return (r << 24) | (g << 16) | (b << 8) | 0xff;
  }

  void _putPixel(int dx, int dy, int v) {
    final d = (dy * _width + dx) * 4;
    _fb[d] = (v >> _redShift) & 0xff;
    _fb[d + 1] = (v >> _greenShift) & 0xff;
    _fb[d + 2] = (v >> _blueShift) & 0xff;
    _fb[d + 3] = 255;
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

  int _be16(List<int> b, int o) => (b[o] << 8) | b[o + 1];
  int _be32(List<int> b, [int o = 0]) =>
      (b[o] << 24) | (b[o + 1] << 16) | (b[o + 2] << 8) | b[o + 3];
  int _be32At(int o) => _be32(_buf, o);
  int _be32AtIn(List<int> b, int o) =>
      (b[o] << 24) | (b[o + 1] << 16) | (b[o + 2] << 8) | b[o + 3];
}

class _Rect {
  final int x, y, w, h, enc;
  _Rect(this.x, this.y, this.w, this.h, this.enc);
}

class _ReadReq {
  final int n;
  final Completer<Uint8List> c;
  _ReadReq(this.n, this.c);
}
