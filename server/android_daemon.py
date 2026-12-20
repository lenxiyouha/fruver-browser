#!/usr/bin/env python3
"""fruver Android VM：用 KVM 启动 Android-x86，提供原生 VNC 桌面。

- 系统以 ISO 的 live 模式运行，/data 落在独立的 qcow2 数据盘（重启不丢 APK/Magisk）。
- QEMU 自带 VNC 监听 127.0.0.1:5901，由 websockify -> nginx /android-ws 暴露给 App。
- 通过 QMP(socket) 提供电源管理与按键注入能力。
"""
import json
import os
import shutil
import signal
import subprocess
import time
from pathlib import Path

ROOT = Path(os.environ.get("FRUVER_ANDROID_DIR", "/root/android-vm"))
ISO = ROOT / "android-x86_64-9.0-r2.iso"
DATA_IMG = ROOT / "data.qcow2"
VNC_PORT = int(os.environ.get("FRUVER_ANDROID_VNC", "5901"))
QMP_SOCK = ROOT / "qmp.sock"
MEM = os.environ.get("FRUVER_ANDROID_MEM", "4096M")
SMP = os.environ.get("FRUVER_ANDROID_SMP", "2")
RES = os.environ.get("FRUVER_ANDROID_RES", "1280x720")

_procs = []


def log(*a):
    print("[android]", *a, flush=True)


def ensure_data_disk():
    if not ISO.exists():
        raise RuntimeError("ISO 不存在: %s" % ISO)
    if not DATA_IMG.exists():
        log("创建数据盘 %s (8G)" % DATA_IMG)
        subprocess.run(
            ["qemu-img", "create", "-f", "qcow2", str(DATA_IMG), "8G"],
            check=True,
        )


def build_cmd():
    cmd = [
        "qemu-system-x86_64",
        "-enable-kvm",
        "-m", MEM,
        "-smp", SMP,
        "-vga", "std",
        "-display", "none",
        "-vnc", "127.0.0.1:%d" % (VNC_PORT - 5900),
        "-k", "en-us",
        "-cdrom", str(ISO),
        "-drive", "file=%s,format=qcow2,if=virtio" % DATA_IMG,
        "-netdev", "user,id=n1,hostfwd=tcp::5555-:5555",
        "-device", "e1000,netdev=n1",
        "-qmp", "unix:%s,server,nowait" % QMP_SOCK,
        "-no-reboot",
    ]
    return cmd


def spawn(name, cmd):
    logf = ROOT / ("%s.log" % name)
    lf = open(logf, "wb")
    p = subprocess.Popen(cmd, stdout=lf, stderr=subprocess.STDOUT,
                         stdin=subprocess.DEVNULL)
    _procs.append((name, p))
    log("启动", name, "pid", p.pid)
    return p


def stop_all():
    for name, p in _procs:
        try:
            p.terminate()
        except Exception:
            pass
    for name, p in _procs:
        try:
            p.wait(timeout=6)
        except Exception:
            try:
                p.kill()
            except Exception:
                pass
    _procs.clear()


def main():
    ROOT.mkdir(parents=True, exist_ok=True)
    ensure_data_disk()

    def on_sig(signum, frame):
        log("收到信号", signum, "退出")
        stop_all()
        raise SystemExit(0)

    signal.signal(signal.SIGTERM, on_sig)
    signal.signal(signal.SIGINT, on_sig)

    try:
        os.unlink(QMP_SOCK)
    except OSError:
        pass

    # websockify: 5901 -> 6081（给 nginx /android-ws）
    spawn("websockify", [
        "websockify", "--web", "/usr/share/novnc/", "6081",
        "127.0.0.1:%d" % VNC_PORT,
    ])
    time.sleep(0.5)

    cmd = build_cmd()
    proc = spawn("qemu", cmd)
    while True:
        code = proc.poll()
        if code is not None:
            log("qemu 退出 code=%s，5 秒后重启" % code)
            tail = (ROOT / "qemu.log").read_text(errors="ignore")[-1500:]
            log("日志尾部:\n" + tail)
            stop_all()
            time.sleep(5)
            try:
                os.unlink(QMP_SOCK)
            except OSError:
                pass
            proc = spawn("qemu", build_cmd())
        time.sleep(2)


if __name__ == "__main__":
    main()
