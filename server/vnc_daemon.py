#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
fruver browser - VNC 会话守护进程（v2.1.0）
================================================
给 App 的「VNC 模式」提供一台跑在服务器上的真实浏览器（移动端竖屏视口）：

    Xvfb (:99, 500x760)  ->  Chromium (有界面, 移动 UA, CDP 9222)
                         ->  x11vnc (只监听 127.0.0.1:5900, VNC 密码=token)
                         ->  websockify (只监听 127.0.0.1:6080, 供 nginx /vnc-ws 反代)

Flask 服务（server.py）通过 CDP 端口 9222 控制远程浏览器：
  /api/vnc/open   导航到指定网址
  /api/vnc/back   后退        /api/vnc/forward 前进
  /api/vnc/reload 刷新        /api/vnc/current 读取当前网址（切回渲染模式时同步用）

由 systemd 服务 fruver-vnc 管理；任何子进程退出都会整体退出并由 systemd 重启。
环境变量:
  FRUVER_TOKEN        访问令牌（同时作为 VNC 密码，取前 8 位）
  FRUVER_VNC_W/H      VNC 画面尺寸，默认 500x760（手机竖屏比例，Chromium 最小窗口宽度 500）
  FRUVER_CHROME       Chromium 可执行文件路径（可选，自动查找 Playwright 自带版本）
  FRUVER_DATA         数据目录，默认 <脚本目录>/fruver_data
"""
import json
import os
import shutil
import signal
import subprocess
import sys
import time
from pathlib import Path

BASE = Path(__file__).resolve().parent
DATA_DIR = Path(os.environ.get("FRUVER_DATA", str(BASE / "fruver_data")))
PROFILE_DIR = DATA_DIR / "vnc_profile"
DISPLAY = os.environ.get("FRUVER_VNC_DISPLAY", ":99")
VNC_W = int(os.environ.get("FRUVER_VNC_W", "500"))
VNC_H = int(os.environ.get("FRUVER_VNC_H", "760"))
CDP_PORT = int(os.environ.get("FRUVER_VNC_CDP_PORT", "9222"))
VNC_PORT = int(os.environ.get("FRUVER_VNC_RFB_PORT", "5900"))
WS_PORT = int(os.environ.get("FRUVER_VNC_WS_PORT", "6080"))
TOKEN = os.environ.get("FRUVER_TOKEN", "").strip()

# 移动端 UA（Android Chrome）：让网站返回移动版页面，在 390 宽的视口里就是移动端布局
MOBILE_UA = ("Mozilla/5.0 (Linux; Android 13; Pixel 7) AppleWebKit/537.36 "
             "(KHTML, like Gecko) Chrome/120.0.0.0 Mobile Safari/537.36")

_procs = []
LOG_DIR = DATA_DIR / "vnc_logs"


def log(msg):
    print(f"[fruver-vnc] {msg}", flush=True)


def find_chrome():
    env = os.environ.get("FRUVER_CHROME", "").strip()
    if env and os.path.isfile(env):
        return env
    pw = Path(os.environ.get("PLAYWRIGHT_BROWSERS_PATH", str(BASE / ".pw-browsers")))
    found = []
    for pat in ("chromium-*/chrome-linux64/chrome", "chromium-*/chrome-linux/chrome"):
        found += sorted(pw.glob(pat), reverse=True)
    for p in ("/usr/bin/chromium", "/usr/bin/chromium-browser", "/usr/bin/google-chrome",
              "/usr/bin/google-chrome-stable"):
        found.append(Path(p))
    for c in found:
        if c.is_file():
            return str(c)
    return None


def spawn(name, cmd):
    log("启动 %s" % name)
    LOG_DIR.mkdir(parents=True, exist_ok=True)
    lf = open(LOG_DIR / ("%s.log" % name), "wb")
    p = subprocess.Popen(cmd, stdout=lf, stderr=subprocess.STDOUT,
                         stdin=subprocess.DEVNULL)
    _procs.append((name, p))
    return p


def tail_log(name, lines=12):
    try:
        data = (LOG_DIR / ("%s.log" % name)).read_text(encoding="utf-8", errors="ignore")
        for ln in data.strip().splitlines()[-lines:]:
            log("  [%s] %s" % (name, ln[:300]))
    except Exception:
        pass


def stop_all():
    for name, p in _procs:
        if p.poll() is None:
            try:
                p.terminate()
            except Exception:
                pass
    deadline = time.time() + 4
    while time.time() < deadline and any(p.poll() is None for _, p in _procs):
        time.sleep(0.1)
    for name, p in _procs:
        if p.poll() is None:
            try:
                p.kill()
            except Exception:
                pass


def main():
    stop = {"flag": False}

    def _on_signal(signum, frame):
        stop["flag"] = True

    signal.signal(signal.SIGTERM, _on_signal)
    signal.signal(signal.SIGINT, _on_signal)

    for tool in ("Xvfb", "x11vnc", "websockify"):
        if not shutil.which(tool):
            log("缺少依赖：%s（Ubuntu/Debian 执行：apt-get install -y xvfb x11vnc novnc websockify）" % tool)
            return 1
    chrome = find_chrome()
    if not chrome:
        log("找不到 Chromium，请安装 chromium 或设置 FRUVER_CHROME")
        return 1
    log("Chromium: %s" % chrome)
    log("画面尺寸: %dx%d  显示: %s" % (VNC_W, VNC_H, DISPLAY))

    PROFILE_DIR.mkdir(parents=True, exist_ok=True)
    os.environ["DISPLAY"] = DISPLAY  # Chromium 必须通过 DISPLAY 环境变量找到 Xvfb
    disp_num = DISPLAY.lstrip(":")

    # 清理残留的 X 锁（只有本服务会使用该 display）
    for f in ("/tmp/.X%s-lock" % disp_num, "/tmp/.X11-unix/X%s" % disp_num):
        try:
            os.unlink(f)
        except OSError:
            pass

    # 清理“上次未正常关闭”的恢复提示状态（服务重启会杀 Chrome，避免弹出 Restore pages）
    try:
        pref = PROFILE_DIR / "Default" / "Preferences"
        if pref.is_file():
            data = json.loads(pref.read_text(encoding="utf-8"))
            prof = data.setdefault("profile", {})
            prof["exit_type"] = "Normal"
            prof["exited_cleanly"] = True
            pref.write_text(json.dumps(data), encoding="utf-8")
    except Exception:
        pass

    # 清理上次被杀掉后残留的 Chrome 单例锁
    for f in ("SingletonLock", "SingletonCookie", "SingletonSocket"):
        try:
            os.unlink(PROFILE_DIR / f)
        except OSError:
            pass

    # 1) 虚拟显示
    spawn("Xvfb", ["Xvfb", DISPLAY, "-screen", "0", "%dx%dx24" % (VNC_W, VNC_H),
                   "-nolisten", "tcp", "-ac"])
    x_sock = "/tmp/.X11-unix/X%s" % disp_num
    for _ in range(80):
        if stop["flag"] or os.path.exists(x_sock):
            break
        time.sleep(0.1)
    if stop["flag"]:
        stop_all()
        return 0
    time.sleep(0.6)  # 等 X server 完成初始化，避免 Chromium 过早连接被拒

    # 2) Chromium（无边框 kiosk 全屏；移动端视口 + 移动 UA；CDP 只监听本机）
    chrome_cmd = [
        chrome,
        "--no-sandbox",
        "--disable-dev-shm-usage",
        "--disable-gpu",
        "--kiosk",
        "--test-type",
        "--hide-crash-restore-bubble",
        "--disable-infobars",
        "--remote-debugging-port=%d" % CDP_PORT,
        "--remote-debugging-address=127.0.0.1",
        "--remote-allow-origins=*",
        "--user-data-dir=%s" % PROFILE_DIR,
        "--window-size=%d,%d" % (VNC_W, VNC_H),
        "--window-position=0,0",
        "--user-agent=%s" % MOBILE_UA,
        "--lang=zh-CN",
        "--accept-lang=zh-CN,zh",
        "--no-first-run",
        "--no-default-browser-check",
        "--disable-session-crashed-bubble",
        "--disable-features=Translate,TranslateUI",
        "--disable-notifications",
        "--hide-scrollbars",
        "--password-store=basic",
        "--use-mock-keychain",
        "--force-device-scale-factor=1",
        "about:blank",
    ]
    spawn("chromium", chrome_cmd)

    # 3) x11vnc（只监听 127.0.0.1，密码=token 前 8 位，空 token 则无密码）
    vnc_cmd = ["x11vnc", "-display", DISPLAY, "-forever", "-shared",
               "-rfbport", str(VNC_PORT), "-localhost", "-nolookup",
               "-quiet", "-desktop", "fruver-vnc"]
    vnc_pw = TOKEN[:8]
    if vnc_pw:
        vnc_cmd += ["-passwd", vnc_pw]
    else:
        vnc_cmd += ["-nopw"]
    spawn("x11vnc", vnc_cmd)

    # 4) websockify（把 WebSocket 转成 VNC TCP，只监听本机，由 nginx /vnc-ws 反代）
    spawn("websockify", ["websockify", "127.0.0.1:%d" % WS_PORT,
                         "127.0.0.1:%d" % VNC_PORT])

    log("就绪：CDP=127.0.0.1:%d  VNC=127.0.0.1:%d  WS=127.0.0.1:%d"
        % (CDP_PORT, VNC_PORT, WS_PORT))
    while not stop["flag"]:
        time.sleep(1.0)
        for name, p in _procs:
            code = p.poll()
            if code is not None:
                log("%s 已退出 (code=%s)，整体重启" % (name, code))
                tail_log(name)
                stop_all()
                return 1
    log("收到停止信号，清理子进程")
    stop_all()
    return 0


if __name__ == "__main__":
    sys.exit(main())
