import 'dart:typed_data';

/// RFB 帧更新解码器（纯 Dart，无网络依赖），便于测试与性能优化。
///
/// 支持 Raw(0) / CopyRect(1) / Hextile(5)。像素格式约定为 32bpp little-endian、
/// R shift 0 / G shift 8 / B shift 16 —— 线上 4 字节顺序即 R,G,B,X。
/// Hextile 严格按 RFC 6143 §7.7.4 实现（含背景/前景跨块继承）。
class RfbFrameDecoder {
  final int width;
  final int height;

  /// 解码后的 RGBA 帧缓冲（width*height*4）。
  final Uint8List rgba;

  final Uint8List _bg = Uint8List.fromList([0, 0, 0, 255]);
  final Uint8List _fg = Uint8List.fromList([0, 0, 0, 255]);

  static const encRaw = 0;
  static const encCopyRect = 1;
  static const encHextile = 5;

  RfbFrameDecoder(this.width, this.height) : rgba = Uint8List(width * height * 4);

  /// 解析一帧 FramebufferUpdate。`buf` 必须从消息头（type=0）开始。
  /// 数据完整时返回消耗字节数（>0）；数据不足返回 0（不修改已提交状态）。
  int decodeUpdate(List<int> buf) {
    if (buf.length < 4) return 0;
    final nRect = (buf[2] << 8) | buf[3];
    int p = 4;

    // 快照 hextile 继承状态，数据不足时回滚
    final bg0 = _bg[0], bg1 = _bg[1], bg2 = _bg[2];
    final fg0 = _fg[0], fg1 = _fg[1], fg2 = _fg[2];
    void rollback() {
      _bg[0] = bg0; _bg[1] = bg1; _bg[2] = bg2;
      _fg[0] = fg0; _fg[1] = fg1; _fg[2] = fg2;
    }

    for (int i = 0; i < nRect; i++) {
      if (buf.length < p + 12) {
        rollback();
        return 0;
      }
      final x = (buf[p] << 8) | buf[p + 1];
      final y = (buf[p + 2] << 8) | buf[p + 3];
      final w = (buf[p + 4] << 8) | buf[p + 5];
      final h = (buf[p + 6] << 8) | buf[p + 7];
      final enc = _be32(buf, p + 8);
      p += 12;

      if (enc == encRaw) {
        final need = w * h * 4;
        if (buf.length < p + need) {
          rollback();
          return 0;
        }
        _copyRaw(x, y, w, h, buf, p);
        p += need;
      } else if (enc == encCopyRect) {
        if (buf.length < p + 4) {
          rollback();
          return 0;
        }
        final sx = (buf[p] << 8) | buf[p + 1];
        final sy = (buf[p + 2] << 8) | buf[p + 3];
        p += 4;
        _copyRect(x, y, w, h, sx, sy);
      } else if (enc == encHextile) {
        final consumed = _hextile(x, y, w, h, buf, p);
        if (consumed < 0) {
          rollback();
          return 0;
        }
        p += consumed;
      } else {
        // 未知编码（不应出现）
        return -1;
      }
    }
    return p;
  }

  void _copyRaw(int x, int y, int w, int h, List<int> src, int off) {
    for (int row = 0; row < h; row++) {
      final dy = y + row;
      if (dy < 0 || dy >= height) continue;
      final sr = off + row * w * 4;
      for (int col = 0; col < w; col++) {
        final dx = x + col;
        if (dx < 0 || dx >= width) continue;
        final s = sr + col * 4;
        final d = (dy * width + dx) * 4;
        rgba[d] = src[s];
        rgba[d + 1] = src[s + 1];
        rgba[d + 2] = src[s + 2];
        rgba[d + 3] = 255;
      }
    }
  }

  void _copyRect(int x, int y, int w, int h, int sx, int sy) {
    for (int row = 0; row < h; row++) {
      final sy2 = sy + row, dy2 = y + row;
      if (sy2 < 0 || sy2 >= height || dy2 < 0 || dy2 >= height) continue;
      for (int col = 0; col < w; col++) {
        final sx2 = sx + col, dx2 = x + col;
        if (sx2 < 0 || sx2 >= width || dx2 < 0 || dx2 >= width) continue;
        final s = (sy2 * width + sx2) * 4;
        final d = (dy2 * width + dx2) * 4;
        rgba[d] = rgba[s];
        rgba[d + 1] = rgba[s + 1];
        rgba[d + 2] = rgba[s + 2];
        rgba[d + 3] = 255;
      }
    }
  }

  int _hextile(int rx, int ry, int rw, int rh, List<int> buf, int start) {
    int p = start;
    for (int ty = 0; ty < rh; ty += 16) {
      final th = ty + 16 > rh ? rh - ty : 16;
      for (int tx = 0; tx < rw; tx += 16) {
        final tw = tx + 16 > rw ? rw - tx : 16;
        if (buf.length < p + 1) return -1;
        final flags = buf[p++];

        if (flags & 1 != 0) {
          final need = tw * th * 4;
          if (buf.length < p + need) return -1;
          _copyRaw(rx + tx, ry + ty, tw, th, buf, p);
          p += need;
          continue;
        }

        if (flags & 2 != 0) {
          if (buf.length < p + 4) return -1;
          _bg[0] = buf[p]; _bg[1] = buf[p + 1]; _bg[2] = buf[p + 2];
          p += 4;
        }
        if (flags & 4 != 0) {
          if (buf.length < p + 4) return -1;
          _fg[0] = buf[p]; _fg[1] = buf[p + 1]; _fg[2] = buf[p + 2];
          p += 4;
        }

        // 整块铺背景
        final b0 = _bg[0], b1 = _bg[1], b2 = _bg[2];
        for (int row = 0; row < th; row++) {
          final dy = ry + ty + row;
          if (dy < 0 || dy >= height) continue;
          for (int col = 0; col < tw; col++) {
            final dx = rx + tx + col;
            if (dx < 0 || dx >= width) continue;
            final d = (dy * width + dx) * 4;
            rgba[d] = b0; rgba[d + 1] = b1; rgba[d + 2] = b2; rgba[d + 3] = 255;
          }
        }

        if (flags & 8 != 0) {
          if (buf.length < p + 1) return -1;
          final nSub = buf[p++];
          for (int s = 0; s < nSub; s++) {
            int c0, c1, c2;
            if (flags & 16 != 0) {
              if (buf.length < p + 4) return -1;
              c0 = buf[p]; c1 = buf[p + 1]; c2 = buf[p + 2];
              p += 4;
            } else {
              c0 = _fg[0]; c1 = _fg[1]; c2 = _fg[2];
            }
            if (buf.length < p + 2) return -1;
            final xy = buf[p++];
            final wh = buf[p++];
            final sx = xy >> 4;
            final sy = xy & 0x0f;
            final sw = (wh >> 4) + 1;
            final sh = (wh & 0x0f) + 1;
            final maxW = tw - sx;
            final maxH = th - sy;
            final dw = sw > maxW ? maxW : sw;
            final dh = sh > maxH ? maxH : sh;
            for (int row = 0; row < dh; row++) {
              final dy = ry + ty + sy + row;
              if (dy < 0 || dy >= height) continue;
              for (int col = 0; col < dw; col++) {
                final dx = rx + tx + sx + col;
                if (dx < 0 || dx >= width) continue;
                final d = (dy * width + dx) * 4;
                rgba[d] = c0; rgba[d + 1] = c1; rgba[d + 2] = c2; rgba[d + 3] = 255;
              }
            }
          }
        }
      }
    }
    return p - start;
  }

  static int _be32(List<int> b, int o) =>
      (b[o] << 24) | (b[o + 1] << 16) | (b[o + 2] << 8) | b[o + 3];
}
