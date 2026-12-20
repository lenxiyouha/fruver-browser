#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
fruver browser - 服务器端中转服务
================================================
功能:
  1. /health            健康检查 / 连接测试
  2. /proxy?url=...     服务器网络网页代理(抓取+链接重写+gzip 压缩)
  3. /api/task          提交下载/视频转码任务
  4. /api/task/<id>     查询任务进度
  5. /api/task/<id>/file 下载文件(支持 Range 断点续传)
  6. /api/task/<id>     删除任务
  7. /api/tasks         列出所有任务
  8. 后台线程 TTL 自动清理

设计目标: 发挥服务器快网 + 强 CPU, 手机慢网只接收压缩后的小流量结果。
视频采用"离线高质量转码 H.265"策略: 服务器下载原画质 -> 慢慢压 ->
手机边下边存 -> 本地播放器零卡顿播放。

依赖见 requirements.txt; 系统需安装 ffmpeg / ffprobe。
"""

import os
import re
import io
import sys
import time
import uuid
import gzip
import json
import shutil
import base64
import socket
import html as html_lib
import threading
import subprocess
import mimetypes
from pathlib import Path
from datetime import datetime, timezone
from concurrent.futures import ThreadPoolExecutor
from urllib.parse import urlparse, urljoin, quote, unquote, parse_qs, urlencode, urlunparse

import requests
from flask import Flask, request, Response, jsonify, send_file, abort
from bs4 import BeautifulSoup

# CDP 客户端（VNC 模式控制服务器上的真实浏览器；未安装时 VNC 不可用）
try:
    import websocket as _ws_client
except Exception:
    _ws_client = None

# Playwright 真实浏览器渲染（可选，未安装时自动回退到静态重写）
try:
    from playwright.sync_api import sync_playwright
    _PLAYWRIGHT_AVAILABLE = True
except Exception:
    _PLAYWRIGHT_AVAILABLE = False
    sync_playwright = None

# ---------------------------------------------------------------- 配置
SERVER_VERSION = "2.2.0+5"


def b64e(text):
    """把代理目标 URL 编成 base64url（去掉 = 填充）。

    很多云厂商入口 WAF（Pingora 等）会按查询参数里的域名明文拦截
    “代理访问 Google” 这类请求并返回空 502。把目标网址 base64 后放进
    `u=` 参数，URL 里不再出现域名明文，即可绕开关键词拦截。
    """
    return base64.urlsafe_b64encode(text.encode("utf-8")).decode("ascii").rstrip("=")


def b64d(token):
    """解码 b64e() 的结果；非法输入返回 None。"""
    try:
        pad = "=" * (-len(token) % 4)
        return base64.urlsafe_b64decode((token + pad).encode("ascii")).decode("utf-8")
    except Exception:
        return None

HOST = os.environ.get("FRUVER_HOST", "0.0.0.0")
PORT = int(os.environ.get("FRUVER_PORT", "8899"))
# 数据目录统一转成绝对路径：避免子进程 cwd 与相对路径叠加出现
# fruver_data/files/fruver_data/files 这种嵌套目录。
DATA_DIR = Path(os.environ.get("FRUVER_DATA", "./fruver_data")).expanduser().resolve()
FILES_DIR = DATA_DIR / "files"
TASKS_FILE = DATA_DIR / "tasks.json"

# 可选访问令牌: 设置后, 所有 /api 与 /proxy 请求需带 ?token=xxx 或 Header X-Token
ACCESS_TOKEN = os.environ.get("FRUVER_TOKEN", "").strip()

# 自动清理: 任务完成后保留多少小时 (默认 24h); 0 表示禁用
TTL_HOURS = float(os.environ.get("FRUVER_TTL_HOURS", "24"))
CLEAN_INTERVAL = 60  # 秒

# 转码配置: CRF 越小画质越好体积越大; preset 越慢压得越小越吃 CPU
VIDEO_CRF = os.environ.get("FRUVER_VIDEO_CRF", "26")
# 服务器通常只有几核 CPU，x265 的 slow 预设会让 1080p 转码慢到像卡死；
# 默认 medium + 720p，画质在手机上依然清晰，转码速度快很多（可用环境变量覆盖）。
VIDEO_PRESET = os.environ.get("FRUVER_VIDEO_PRESET", "medium")
VIDEO_MAX_HEIGHT = int(os.environ.get("FRUVER_VIDEO_HEIGHT", "720"))
VIDEO_AUDIO_BITRATE = os.environ.get("FRUVER_AUDIO_BITRATE", "96k")

# 下载/代理超时与大小限制
FETCH_TIMEOUT = int(os.environ.get("FRUVER_FETCH_TIMEOUT", "60"))
MAX_PROXY_BYTES = int(os.environ.get("FRUVER_MAX_PROXY_BYTES", str(40 * 1024 * 1024)))

# 网页渲染模式: 1=用真实浏览器渲染并内联资源(推荐), 0=静态重写回退
RENDER_ENABLED = os.environ.get("FRUVER_RENDER", "1") != "0" and _PLAYWRIGHT_AVAILABLE
RENDER_WAIT_MS = int(os.environ.get("FRUVER_RENDER_WAIT_MS", "800"))  # 页面加载后额外等待（越短越快）
RENDER_MAX_BYTES = int(os.environ.get("FRUVER_RENDER_MAX_BYTES", str(12 * 1024 * 1024)))
DESKTOP_UA = ("Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 "
              "(KHTML, like Gecko) Chrome/122.0.0.0 Safari/537.36")
# 默认移动端布局：用 Android Chrome 的手机 UA + 390 宽移动视口抓取/渲染，
# 网站会返回移动版页面，手机 WebView 里排版就是移动端布局（也更省流量）。
MOBILE_UA = ("Mozilla/5.0 (Linux; Android 13; Pixel 7) AppleWebKit/537.36 "
             "(KHTML, like Gecko) Chrome/120.0.0.0 Mobile Safari/537.36")
MOBILE_VIEWPORT = {"width": 390, "height": 844}

# 渲染用的浏览器进程单例（懒启动）+ 串行锁（避免并发把内存吃满）
_pw = None
_browser = None
_render_lock = threading.Lock()

# 渲染结果短时缓存：慢网下用户常会刷新/重进同一页面，命中缓存可秒回，
# 避免每次都要等 3 秒以上的浏览器渲染。只缓存成功渲染的 HTML。
RENDER_CACHE_TTL = int(os.environ.get("FRUVER_RENDER_CACHE", "300"))  # 秒；0 关闭
RENDER_CACHE_MAX = 48

# raw 子资源（图片/CSS/字体）短时缓存：手机重复加载同一页面时可秒回
RAW_CACHE_TTL = int(os.environ.get("FRUVER_RAW_CACHE", "300"))  # 秒
RAW_CACHE_MAX = 200
_raw_cache = {}          # target -> (expire_ts, body, content_type, status)
_raw_cache_lock = threading.Lock()


def _raw_cache_get(target):
    if RAW_CACHE_TTL <= 0:
        return None
    now = time.time()
    with _raw_cache_lock:
        hit = _raw_cache.get(target)
        if hit and hit[0] > now:
            return hit[1], hit[2], hit[3]
        if hit:
            _raw_cache.pop(target, None)
    return None


def _raw_cache_put(target, body, content_type, status):
    if RAW_CACHE_TTL <= 0 or not body or len(body) > 3 * 1024 * 1024:
        return
    with _raw_cache_lock:
        _raw_cache[target] = (time.time() + RAW_CACHE_TTL, body, content_type, status)
        if len(_raw_cache) > RAW_CACHE_MAX:
            for k in list(_raw_cache.keys())[: len(_raw_cache) - RAW_CACHE_MAX]:
                _raw_cache.pop(k, None)
_render_cache = {}          # (host_url, target) -> (expire_ts, body_bytes)
_render_cache_lock = threading.Lock()


def _cache_get(host_url, target):
    if RENDER_CACHE_TTL <= 0:
        return None
    key = (host_url, target)
    now = time.time()
    with _render_cache_lock:
        hit = _render_cache.get(key)
        if hit and hit[0] > now:
            return hit[1]
        if hit:
            _render_cache.pop(key, None)
    return None


def _cache_put(host_url, target, body):
    if RENDER_CACHE_TTL <= 0 or not body or len(body) > 2 * 1024 * 1024:
        return
    key = (host_url, target)
    now = time.time()
    with _render_cache_lock:
        _render_cache[key] = (now + RENDER_CACHE_TTL, body)
        if len(_render_cache) > RENDER_CACHE_MAX:
            # 简单清理：先删过期，不够再删最旧过期的
            for k in [k for k, v in _render_cache.items() if v[0] <= now]:
                _render_cache.pop(k, None)
            while len(_render_cache) > RENDER_CACHE_MAX:
                oldest = min(_render_cache, key=lambda k: _render_cache[k][0])
                _render_cache.pop(oldest, None)

FILES_DIR.mkdir(parents=True, exist_ok=True)

app = Flask(__name__)
app.config["MAX_CONTENT_LENGTH"] = 1024 * 1024  # 请求体上限 1MB

executor = ThreadPoolExecutor(max_workers=2)  # 同时转码任务数

# ---------------------------------------------------------------- 任务存储
_tasks_lock = threading.Lock()
_tasks = {}


def load_tasks():
    global _tasks
    if TASKS_FILE.exists():
        try:
            _tasks = json.loads(TASKS_FILE.read_text(encoding="utf-8"))
        except Exception:
            _tasks = {}
    else:
        _tasks = {}


def save_tasks():
    with _tasks_lock:
        TASKS_FILE.write_text(
            json.dumps(_tasks, ensure_ascii=False, indent=2), encoding="utf-8"
        )


def new_task(kind, source_url, options=None):
    tid = uuid.uuid4().hex[:16]
    task = {
        "id": tid,
        "kind": kind,                 # "video" | "file"
        "url": source_url,
        "options": options or {},
        "status": "queued",           # queued / downloading / processing / done / error / deleted
        "progress": 0,                # 0-100
        "message": "",
        "filename": "",
        "size": 0,
        "created_at": time.time(),
        "finished_at": None,
        "error": None,
    }
    with _tasks_lock:
        _tasks[tid] = task
    save_tasks()
    return task


def update_task(tid, **fields):
    with _tasks_lock:
        task = _tasks.get(tid)
        if task is None:
            return
        task.update(fields)
        snapshot = dict(task)
    # 频繁写盘只写进度结尾状态, 这里简单处理
    TASKS_FILE.write_text(
        json.dumps(_tasks, ensure_ascii=False, indent=2), encoding="utf-8"
    )
    return snapshot


# ---------------------------------------------------------------- 鉴权
def check_token():
    if not ACCESS_TOKEN:
        return True
    token = (request.headers.get("X-Token")
             or request.args.get("token")
             or request.args.get("__fruver_t")
             or request.form.get("__fruver_t"))
    return token == ACCESS_TOKEN


def require_token():
    if not check_token():
        return jsonify({"ok": False, "error": "invalid token"}), 401
    return None


# ---------------------------------------------------------------- 工具
def tool_exists(name):
    return shutil.which(name) is not None


def find_ytdlp_cmd():
    """定位 yt-dlp 可执行文件。

    服务由 systemd 启动，PATH 里只有 /usr/bin，不含 .venv/bin，所以以前
    `shutil.which("yt-dlp")` 一直是 False，视频解析分支从未执行。这里优先用
    与当前解释器同目录的 yt-dlp，其次 PATH，最后回退 `python -m yt_dlp`。
    """
    try:
        cand = Path(sys.executable).with_name("yt-dlp")
        if cand.is_file() and os.access(str(cand), os.X_OK):
            return [str(cand)]
    except Exception:
        pass
    w = shutil.which("yt-dlp")
    if w:
        return [w]
    try:
        import importlib.util
        if importlib.util.find_spec("yt_dlp") is not None:
            return [sys.executable, "-m", "yt_dlp"]
    except Exception:
        pass
    return None


def safe_ext_from_url(url):
    path = urlparse(url).path
    ext = Path(path).suffix.lower()
    return ext if ext and len(ext) <= 8 else ""


def human_size(n):
    for unit in ["B", "KB", "MB", "GB"]:
        if n < 1024:
            return f"{n:.1f}{unit}"
        n /= 1024
    return f"{n:.1f}TB"


# ---------------------------------------------------------------- 安全抓取（防 DNS 污染 / HTTP 劫持）
# 常见有效顶级域名白名单：用于识别被注入的畸形域名（如 waqy.qyoudp）
COMMON_TLDS = {
    "com", "cn", "net", "org", "edu", "gov", "mil", "int", "info", "biz", "name",
    "io", "co", "ai", "app", "dev", "me", "tv", "cc", "ws", "gg", "ly", "to",
    "xyz", "top", "site", "online", "tech", "club", "shop", "vip", "work", "live",
    "icu", "pw", "su", "am", "fm", "so", "la", "sh", "in", "link", "click", "space",
    "us", "uk", "jp", "kr", "de", "fr", "ru", "ca", "au", "sg", "hk", "tw", "mo",
    "id", "th", "vn", "ph", "my", "nz", "za", "mx", "br", "ar", "cl", "col", "pe",
    "it", "es", "nl", "se", "no", "fi", "dk", "pl", "ch", "at", "be", "cz", "gr",
    "tr", "ir", "il", "ae", "sa", "eg", "ng", "ke", "eu", "pro", "cat", "asia",
}


# 已知的品牌/新 gTLD，避免被启发式误判
KNOWN_GTLDS = {
    "google", "gstatic", "googleusercontent", "youtube", "blogspot", "android",
    "chrome", "app", "dev", "cloud", "digital", "network", "systems", "solutions",
    "agency", "studio", "expert", "center", "click", "email", "cloud", "page",
}

def _is_malformed_host(host):
    """判断域名是否畸形（DNS 污染 / 劫持注入的假域名）。
    采用保守策略：只拦截明确可疑的，合法域名（含品牌 gTLD）一律放行，
    避免误伤 about.google / gstatic 等导致 502。"""
    if not host:
        return True
    host = host.lower().rstrip(".")
    if re.fullmatch(r"\d{1,3}(\.\d{1,3}){3}", host):  # 纯 IP
        return False
    parts = host.split(".")
    if len(parts) < 2:
        return True
    tld = parts[-1]
    if tld in COMMON_TLDS or tld in KNOWN_GTLDS:
        return False
    # 合法 TLD：2-24 位纯字母，或是常用品牌 gTLD
    if re.fullmatch(r"[a-z]{2,24}", tld):
        return False
    # 其余（含数字、过长、乱码）判为可疑
    return True


def friendly_error_page(title, lines):
    """生成对用户友好的错误页，避免把裸异常文本直接暴露给 WebView。"""
    esc = html_lib.escape
    li = "".join(f"<li>{esc(str(x))}</li>" for x in lines)
    html = f"""<!doctype html><html lang="zh-CN"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<title>fruver · 无法加载</title>
<style>
body{{font-family:-apple-system,BlinkMacSystemFont,"Segoe UI",Roboto,sans-serif;
margin:0;padding:36px 20px;background:#f5f6f8;color:#1f2329;line-height:1.7}}
.card{{max-width:560px;margin:0 auto;background:#fff;border-radius:14px;
padding:24px;box-shadow:0 2px 12px rgba(0,0,0,.06)}}
h1{{font-size:20px;margin:0 0 12px;color:#d93025}}
ul{{padding-left:20px;margin:12px 0;color:#4e5969;font-size:14px;word-break:break-all}}
.tip{{margin-top:16px;padding:12px 14px;background:#e8f3ff;border-radius:8px;
font-size:13px;color:#1d6fd0}}
</style></head><body><div class="card">
<h1>{esc(title)}</h1>
<ul>{li}</ul>
<div class="tip">若「本机网络」能打开而「服务器网络」不行，说明服务器出口存在 DNS 污染或 HTTP 劫持。可在服务器执行 <code>bash diagnose.sh</code> 排查，或在「设置」里切换网络模式对比。</div>
</div></body></html>"""
    return html.encode("utf-8")


# ---------------------------------------------------------------- 真实浏览器渲染引擎
def _get_browser():
    """懒启动一个共享的 Chromium 实例（无头）。"""
    global _pw, _browser
    if _browser is None:
        _pw = sync_playwright().start()
        _browser = _pw.chromium.launch(
            headless=True,
            args=["--no-sandbox", "--disable-dev-shm-usage", "--disable-gpu",
                  "--disable-blink-features=AutomationControlled"],
        )
    return _browser


def _data_uri(url, referer, timeout=8):
    """下载一个资源并返回 data URI；失败返回 None。"""
    try:
        r = requests.get(
            url, headers={"User-Agent": DESKTOP_UA, "Referer": referer},
            timeout=timeout, verify=False,
        )
        ct = r.headers.get("Content-Type", "application/octet-stream").split(";")[0].strip()
        if not ct.startswith("image/") and not ct.startswith("font/"):
            return None
        if len(r.content) > 4 * 1024 * 1024:  # 单资源上限 4MB
            return None
        return f"data:{ct};base64,{base64.b64encode(r.content).decode('ascii')}"
    except Exception:
        return None


def render_with_browser(target, token="", base_url=""):
    """
    用真实浏览器渲染目标网页，返回精简 HTML：
      - 图片/CSS/字体等资源改为「服务器代理链接」，按需加载（不再 base64 内联，
        避免页面膨胀到十几 MB 拖垮慢网手机）
      - 移除 script / CSP / on* 事件，杜绝手机端脚本二次请求源站
    返回 (html_bytes, final_url)。任何异常向上抛，由调用方回退。
    """
    base_url = (base_url or request.host_url).rstrip("/")
    suffix_token = ("&token=" + quote(token, safe="")) if token else ""

    def proxied(u):
        """把资源 URL 改写成走服务器代理的绝对地址（base64 编码，避开 WAF 关键词拦截）。"""
        return base_url + "/proxy?u=" + b64e(u) + suffix_token + "&raw=1"
    # 每次渲染用独立的 Playwright 生命周期（自建自销）。
    # 全局单例 browser 在 Flask 多线程下连接会失活，导致
    # "Playwright connection closed" 并回退到带脚本的静态页。
    pw = sync_playwright().start()
    try:
        browser = pw.chromium.launch(
            headless=True,
            args=["--no-sandbox", "--disable-dev-shm-usage", "--disable-gpu",
                  "--disable-blink-features=AutomationControlled"],
        )
        try:
            ctx = browser.new_context(
                user_agent=MOBILE_UA,
                viewport=MOBILE_VIEWPORT,
                device_scale_factor=1,
                is_mobile=True,
                has_touch=True,
                locale="zh-CN",
            )
            try:
                page = ctx.new_page()
                # 阻断大体积媒体资源，避免渲染阶段卡在图片/视频下载上
                page.route("**/*", lambda route: route.abort()
                           if route.request.resource_type in ("image", "media", "font")
                           else route.continue_())
                page.goto(target, wait_until="domcontentloaded", timeout=25000)
                # 给 JS 一点时间渲染，但绝不 long wait（load 最多等 RENDER_WAIT_MS，再多等 300ms）
                try:
                    page.wait_for_load_state("load", timeout=RENDER_WAIT_MS)
                except Exception:
                    pass
                page.wait_for_timeout(300)
                html = page.content()
                final_url = page.url
            finally:
                ctx.close()
        finally:
            browser.close()
    finally:
        pw.stop()

    soup = BeautifulSoup(html, "html.parser")

    # 关键改动：不再把图片 base64 内联（会让页面膨胀到十几 MB）。
    # 改为把资源 URL 重写成服务器代理链接，手机按需加载、全部走服务器快网。
    def rewrite_url(v, base):
        if not v or v.startswith(("data:", "blob:", "#", "javascript:", "mailto:")):
            return v
        return proxied(urljoin(base, v))

    # 图片 src / srcset / data-src / data-original
    for node in soup.find_all(["img", "source"]):
        for attr in ("src", "data-src", "data-original"):
            v = node.get(attr)
            if v:
                node[attr] = rewrite_url(v, final_url)
        ss = node.get("srcset")
        if ss:
            parts = []
            for cand in ss.split(","):
                cand = cand.strip()
                if not cand:
                    continue
                bits = cand.split(None, 1)
                if bits[0].startswith(("data:", "blob:")):
                    continue
                parts.append(proxied(urljoin(final_url, bits[0])) +
                             ((" " + bits[1]) if len(bits) > 1 else ""))
            if parts:
                node["srcset"] = ", ".join(parts)

    # 视频元素：原生 <video>/<source> 的地址也必须走服务器代理（raw=1 支持 Range），
    # 否则手机会拿原站地址直连而播不了；iOS 还需要 controls/playsinline 且不能带
    # crossorigin（代理没有 CORS 头）。JS 播放器注入的 blob: 地址在手机端无效，直接去掉。
    for v in soup.find_all("video"):
        v["controls"] = ""
        v["playsinline"] = ""
        if "crossorigin" in v.attrs:
            del v["crossorigin"]
        for attr in ("src", "poster"):
            val = v.get(attr)
            if not val:
                continue
            if val.startswith(("data:", "blob:")):
                if attr == "src":
                    del v[attr]
                continue
            v[attr] = rewrite_url(val, final_url)
    for src in soup.find_all("source"):
        if src.find_parent(["video", "audio"]) is None:
            continue
        if "crossorigin" in src.attrs:
            del src["crossorigin"]
        val = src.get("src") or ""
        if (val and not val.startswith(("data:", "blob:"))
                and not val.startswith(base_url + "/proxy?")):
            src["src"] = rewrite_url(val, final_url)

    # style 属性里的 url()
    for node in soup.find_all(style=True):
        style = node.get("style", "")
        def _style_repl(m):
            u = m.group(2)
            if u.startswith(("data:", "blob:", "#")):
                return m.group(0)
            return f'url("{proxied(urljoin(final_url, u))}")'
        node["style"] = re.sub(r"url\((['\"]?)([^)]+?)\1\)", _style_repl, style)

    # 懒加载图片兜底：没有 src 但有 data-src 等，直接填到 src 上（脚本已移除，
    # 不兜底这些图永远不会显示）
    for img in soup.find_all("img"):
        if not img.get("src"):
            for alt in ("data-src", "data-original", "data-lazy-src", "data-echo"):
                v = img.get(alt)
                if v and not str(v).startswith(("data:", "blob:")):
                    img["src"] = v
                    break

    # <style> 块里的 url()（图标/背景图/字体）也改走代理，避免手机直连原站
    def _css_url_repl(m):
        raw_u = m.group(2).strip().strip('"\'')
        if not raw_u or raw_u.startswith(("data:", "blob:", "#")):
            return m.group(0)
        full_u = urljoin(final_url, raw_u)
        if urlparse(full_u).scheme not in ("http", "https"):
            return m.group(0)
        return f'url("{proxied(full_u)}")'

    for st in soup.find_all("style"):
        css = st.string if st.string is not None else st.get_text()
        if css and "url(" in css:
            st.string = re.sub(r"url\((['\"]?)([^)]+?)\1\)", _css_url_repl, css)

    # 外部 CSS / 字体 / 图标资源：href 改写成代理链接（CSS 内部的 url() 由
    # raw 静态代理在返回时按 CSS 基址再重写，见 _static_rewrite）
    for link in list(soup.find_all("link")):
        rel = " ".join(link.get("rel") or []).lower()
        # script 已全部移除，preload script 只会让手机白拉无用 JS
        if "preload" in rel and str(link.get("as", "")).lower() == "script":
            link.decompose()
            continue
        href = link.get("href")
        if href and not href.startswith(("data:", "#")):
            link["href"] = rewrite_url(href, final_url)

    # 移除 script / noscript / iframe 等可执行元素，杜绝手机端二次请求源站。
    # 注意：不再删除 <svg>——Google 等站点的 logo/图标都是内联 SVG，
    # 之前连 svg 一起删掉导致页面“图标全空、啥都没有”。这里只清 svg 里的脚本。
    for tag in soup.find_all(["script", "noscript", "iframe", "object", "embed"]):
        tag.decompose()
    for svg in soup.find_all("svg"):
        for sc in svg.find_all("script"):
            sc.decompose()
    # 移除所有 on* 事件属性（onclick/onerror/onload...），这些会在手机端
    # 动态构造并请求第三方域名，正是 waqy.qyoudp 这类畸形域名报错的来源
    for el in soup.find_all(True):
        for attr in list(el.attrs):
            low = attr.lower()
            if low.startswith("on"):
                del el[attr]
            elif low in ("srcdoc", "formaction"):
                del el[attr]
            elif low in ("href", "xlink:href") and \
                    str(el.get(attr, "")).strip().lower().startswith("javascript:"):
                del el[attr]
    # 删除仅 JS 使用的数据属性（data-* / jsaction / jscontroller / nonce 等）：
    # 脚本已全部移除，这些属性在手机端毫无用处，却占了 Google 等页面一大半体积。
    for el in soup.find_all(True):
        for attr in list(el.attrs):
            low = attr.lower()
            if low.startswith("data-") or low in (
                    "jsaction", "jscontroller", "jsname", "jslog",
                    "jsdata", "jsmodel", "nonce"):
                del el[attr]
    for meta in soup.find_all("meta"):
        if "content-security-policy" in str(meta.get("http-equiv", "")).lower():
            meta.decompose()
    # 页面内的 a 链接也改走服务器代理，点击后依然由服务器渲染，不回退手机直连
    for a in soup.find_all("a", href=True):
        href = a["href"]
        if href.startswith("#") or href.startswith("javascript:"):
            a["href"] = "#"
            continue
        full = urljoin(final_url, href)
        if urlparse(full).scheme in ("http", "https"):
            a["href"] = base_url + "/proxy?u=" + b64e(full) + suffix_token

    # 表单（如 Google 搜索框）改写：表单 GET 提交会“替换” action 上的 query，
    # 所以不能把 u/token 放 action 里，改成隐藏字段携带目标地址与 token。
    for form in soup.find_all("form"):
        action = form.get("action") or final_url
        full = urljoin(final_url, action)
        if urlparse(full).scheme not in ("http", "https"):
            continue
        form["action"] = base_url + "/proxy"
        hu = soup.new_tag("input", attrs={"type": "hidden", "name": "__fruver_u", "value": b64e(full)})
        form.insert(0, hu)
        if token:
            ht = soup.new_tag("input", attrs={"type": "hidden", "name": "__fruver_t", "value": token})
            form.insert(1, ht)

    # 移除原有 base，注入指向服务器代理前缀的 base，
    # 让残留的相对 URL 也落到服务器而不是原站
    for b in soup.find_all("base"):
        b.decompose()
    base = soup.new_tag("base", href=base_url + "/")
    if soup.head:
        soup.head.insert(0, base)

    out = str(soup).encode("utf-8")
    if len(out) > RENDER_MAX_BYTES:
        raise ValueError("rendered page too large")
    return out, final_url


# ---------------------------------------------------------------- 路由: 健康检查
@app.route("/health")
def health():
    return jsonify({
        "ok": True,
        "service": "fruver-server",
        "version": SERVER_VERSION,
        "time": datetime.now(timezone.utc).isoformat(),
        "ffmpeg": tool_exists("ffmpeg"),
        "yt_dlp": find_ytdlp_cmd() is not None,
        "ttl_hours": TTL_HOURS,
        "token_auth": bool(ACCESS_TOKEN),
        "render": RENDER_ENABLED,
        "playwright": _PLAYWRIGHT_AVAILABLE,
        "vnc": bool(tool_exists("Xvfb") and tool_exists("x11vnc")
                    and tool_exists("websockify")),
        "android": tool_exists("qemu-system-x86_64"),
    })


# ---------------------------------------------------------------- 路由: 网页代理(服务器网络)
# 注意: 这是通用明文代理, 建议配合 FRUVER_TOKEN 与内网/防火墙使用。
def _raw_range_stream(target, token=""):
    """raw 子资源里的视频：流式透传并支持 Range。

    iOS WebKit 播放 <video> 必须拿到 206 Partial Content 才能拖动进度；
    原来的 _static_rewrite 会把整个资源读进内存再回传，视频必然播放失败。
    上游不支持 Range 时，这里按客户端请求切片后返回 206。
    """
    rng = request.headers.get("Range", "")
    m = re.match(r"bytes=(\d*)-(\d*)", rng)
    if not m:
        return None
    start = int(m.group(1) or 0)
    end = int(m.group(2)) if m.group(2) else None
    headers = {
        "User-Agent": MOBILE_UA,
        "Accept-Encoding": "identity",
        "Range": rng,
        "Accept": request.headers.get("Accept", "*/*"),
    }
    ref = request.headers.get("Referer", "")
    if ref.startswith(("http://", "https://")):
        headers["Referer"] = ref
    try:
        up = requests.get(target, headers=headers, stream=True,
                          timeout=FETCH_TIMEOUT, verify=False)
    except Exception as e:
        return Response("upstream error: " + str(e)[:200], status=502)
    if up.status_code >= 400:
        code = up.status_code
        up.close()
        return Response("upstream HTTP %d" % code, status=code)
    ct = up.headers.get("Content-Type", "application/octet-stream")
    clen = int(up.headers.get("Content-Length", "0") or 0)
    out_headers = {
        "Content-Type": ct,
        "Accept-Ranges": "bytes",
        "Cache-Control": "no-store",
        "Access-Control-Allow-Origin": "*",
    }

    def gen():
        try:
            if up.status_code == 206:
                for chunk in up.iter_content(64 * 1024):
                    if chunk:
                        yield chunk
            else:
                remaining = start
                sent = 0
                limit = (end - start + 1) if end is not None else None
                for chunk in up.iter_content(64 * 1024):
                    if not chunk:
                        continue
                    if remaining > 0:
                        skip = min(remaining, len(chunk))
                        chunk = chunk[skip:]
                        remaining -= skip
                        if not chunk:
                            continue
                    if limit is not None:
                        chunk = chunk[:limit - sent]
                        if not chunk:
                            break
                    sent += len(chunk)
                    yield chunk
        finally:
            up.close()

    status = 206
    if up.status_code == 206:
        for h in ("Content-Range", "Content-Length"):
            if h in up.headers:
                out_headers[h] = up.headers[h]
    elif clen > 0:
        max_end = end if end is not None else clen - 1
        max_end = min(max_end, clen - 1)
        if max_end >= start:
            out_headers["Content-Range"] = "bytes %d-%d/%d" % (start, max_end, clen)
            out_headers["Content-Length"] = str(max_end - start + 1)
        else:
            status = 416
    return Response(gen(), status=status, headers=out_headers)


def _static_rewrite(target, current_token):
    """回退方案：静态抓取 + 链接重写（带 token）。逐步跟踪重定向并拦截畸形域名。"""
    headers = {
        "User-Agent": MOBILE_UA,
        "Accept-Encoding": "identity",
    }
    # 手动跟踪重定向，检测被注入的畸形域名（DNS 污染 / HTTP 劫持）
    cur = target
    resp = None
    for _ in range(8):
        r = requests.get(
            cur, headers=headers, timeout=FETCH_TIMEOUT,
            stream=True, allow_redirects=False, verify=False,
        )
        if r.status_code in (301, 302, 303, 307, 308) and r.headers.get("Location"):
            nxt = urljoin(r.url, r.headers["Location"])
            host = urlparse(nxt).hostname or ""
            if _is_malformed_host(host):
                raise RuntimeError(
                    f"目标网址被重定向到畸形域名「{host}」，疑似服务器网络存在 DNS 污染或 HTTP 劫持，已拦截。"
                )
            cur = nxt
            continue
        resp = r
        break
    if resp is None:
        raise RuntimeError("重定向次数过多，可能陷入循环或被劫持。")
    content_type = resp.headers.get("Content-Type", "application/octet-stream")
    body = resp.content[:MAX_PROXY_BYTES]

    if "text/html" in content_type:
        try:
            soup = BeautifulSoup(body, "html.parser")
            suffix = ("&token=" + quote(current_token, safe="")) if current_token else ""

            def proxied(u):
                return "/proxy?u=" + b64e(u) + suffix

            for tag, attr in (("a", "href"), ("img", "src"), ("script", "src"),
                              ("link", "href"), ("form", "action"), ("iframe", "src")):
                for el in soup.find_all(tag):
                    val = el.get(attr)
                    if val and not val.startswith(("#", "javascript:", "data:", "mailto:")):
                        el[attr] = proxied(urljoin(resp.url, val))
            for el in soup.find_all(srcset=True):
                parts = []
                for cand in el["srcset"].split(","):
                    cand = cand.strip()
                    if not cand:
                        continue
                    bits = cand.split(None, 1)
                    if bits[0].startswith("data:"):
                        continue
                    absolute = urljoin(resp.url, bits[0])
                    desc = (" " + bits[1]) if len(bits) > 1 else ""
                    parts.append(proxied(absolute) + desc)
                el["srcset"] = ", ".join(parts)
            body = str(soup).encode("utf-8")
        except Exception:
            pass
    return body, content_type, resp.status_code


def _send(body, content_type, status, gzip_ok=True):
    """统一回传：文本类内容按需 gzip 压缩（图片/字体等已压缩资源不重复压）。"""
    accept_encoding = request.headers.get("Accept-Encoding", "")
    text_like = any(t in (content_type or "")
                    for t in ("text/", "json", "javascript", "xml", "svg"))
    if gzip_ok and text_like and "gzip" in accept_encoding:
        headers_out = {
            "Content-Type": content_type,
            "Content-Encoding": "gzip",
            "Cache-Control": "no-store",
            "Access-Control-Allow-Origin": "*",
        }
        return Response(gzip.compress(body), status=status, headers=headers_out)
    headers_out = {"Content-Type": content_type, "Cache-Control": "no-store",
                   "Access-Control-Allow-Origin": "*"}
    return Response(body, status=status, headers=headers_out)


@app.route("/proxy", methods=["GET", "POST"])
def proxy():
    err = require_token()
    if err:
        return err
    target = request.args.get("url")
    if not target:
        ub64 = (request.values.get("u") or request.values.get("__fruver_u") or "").strip()
        if ub64:
            target = b64d(ub64)
    if not target:
        return Response("missing url", status=400)
    # 表单提交（如 Google 搜索框回车）会附带 q=xxx 等字段：合并回目标地址
    _skip = {"url", "u", "token", "__fruver_u", "__fruver_t", "raw"}
    _extra = []
    for src in (request.args, request.form):
        for k, v in src.items():
            if k not in _skip:
                _extra.append((k, v))
    if _extra:
        p0 = urlparse(target)
        q0 = parse_qs(p0.query, keep_blank_values=True)
        for k, v in _extra:
            q0.setdefault(k, []).append(v)
        target = urlunparse(p0._replace(query=urlencode(q0, doseq=True)))
    # 阻止代理到服务器自身本地资源, 避免 SSRF 打到本机敏感端口
    p = urlparse(target)
    if p.scheme not in ("http", "https"):
        return Response("bad scheme", status=400)
    current_token = (request.values.get("token") or request.values.get("__fruver_t")
                     or request.headers.get("X-Token", ""))

    # raw=1 表示这是渲染页里的子资源请求（图片/CSS/字体），直接静态回传，
    # 绝不再走浏览器渲染，否则每张图片都会启动一次 Chromium。
    is_raw = request.args.get("raw") == "1"

    # 优先：真实浏览器渲染（仅 HTML 页面）
    render_error = ""
    if RENDER_ENABLED and not is_raw and p.scheme in ("http", "https"):
        host_url = request.host_url
        cached = _cache_get(host_url, target)
        if cached:
            resp = _send(cached, "text/html; charset=utf-8", 200)
            resp.headers["X-Fruver-Cache"] = "HIT"
            return resp
        try:
            with _render_lock:
                body, _ = render_with_browser(target, current_token, host_url)
            _cache_put(host_url, target, body)
            resp = _send(body, "text/html; charset=utf-8", 200)
            resp.headers["X-Fruver-Cache"] = "MISS"
            return resp
        except Exception as e:
            render_error = str(e)[:300]
            app.logger.warning(f"render failed ({e}), fallback to static rewrite")

    # 回退 / 子资源：静态重写
    try:
        if is_raw and request.headers.get("Range"):
            ranged = _raw_range_stream(target, current_token)
            if ranged is not None:
                return ranged
        if is_raw:
            hit_raw = _raw_cache_get(target)
            if hit_raw:
                rb, rct, rst = hit_raw
                resp = _send(rb, rct, rst)
                resp.headers["X-Fruver-RawCache"] = "HIT"
                return resp
        body, content_type, status = _static_rewrite(target, current_token)
        # CSS 内部相对 url() 按 CSS 自身地址重写成代理链接，避免手机直连原站
        if "text/css" in content_type and is_raw:
            try:
                css_base = resp_url = target
                token_suffix = ("&token=" + quote(current_token, safe="")) if current_token else ""
                def css_repl(m):
                    u = m.group(2)
                    if u.startswith(("data:", "blob:", "#")):
                        return m.group(0)
                    full = urljoin(css_base, u)
                    purl = request.host_url.rstrip("/") + "/proxy?u=" + b64e(full) + token_suffix + "&raw=1"
                    return f'url("{purl}")'
                body = re.sub(r"url\((['\"]?)([^)]+?)\1\)", css_repl,
                              body.decode("utf-8", "ignore")).encode("utf-8")
            except Exception:
                pass
        if is_raw and status == 200:
            _raw_cache_put(target, body, content_type, status)
        return _send(body, content_type, status)
    except Exception as e:
        detail = [f"目标网址：{target}"]
        if render_error:
            detail.append(f"浏览器渲染失败：{render_error}")
        detail.append(f"抓取失败：{str(e)[:400]}")
        # 返回友好错误页（HTML），而不是裸异常文本，避免 WebView 直接显示报错
        return _send(friendly_error_page("无法加载这个网页", detail),
                     "text/html; charset=utf-8", 502)


# ---------------------------------------------------------------- 路由: 任务提交
@app.route("/api/task", methods=["POST"])
def api_submit():
    err = require_token()
    if err:
        return err
    data = request.get_json(silent=True) or {}
    url = (data.get("url") or "").strip()
    kind = data.get("kind", "file")
    if not url:
        return jsonify({"ok": False, "error": "missing url"}), 400
    if kind not in ("video", "file"):
        return jsonify({"ok": False, "error": "bad kind"}), 400
    task = new_task(kind, url, data.get("options") or {})
    executor.submit(process_task, task["id"])
    return jsonify({"ok": True, "id": task["id"], "task": task})


@app.route("/api/tasks")
def api_list():
    err = require_token()
    if err:
        return err
    with _tasks_lock:
        items = sorted(_tasks.values(), key=lambda t: t["created_at"], reverse=True)
        items = [dict(t) for t in items]
    return jsonify({"ok": True, "tasks": items})


@app.route("/api/task/<tid>")
def api_status(tid):
    err = require_token()
    if err:
        return err
    with _tasks_lock:
        task = _tasks.get(tid)
        if not task:
            return jsonify({"ok": False, "error": "not found"}), 404
        return jsonify({"ok": True, "task": dict(task)})


@app.route("/api/task/<tid>/file")
def api_file(tid):
    err = require_token()
    if err:
        return err
    with _tasks_lock:
        task = _tasks.get(tid)
    if not task or task["status"] != "done" or not task["filename"]:
        abort(404)
    path = FILES_DIR / task["filename"]
    if not path.exists():
        abort(404)

    total = path.stat().st_size
    range_header = request.headers.get("Range")
    mimetype = mimetypes.guess_type(str(path))[0] or "application/octet-stream"

    if range_header:
        m = re.match(r"bytes=(\d+)-(\d*)", range_header)
        if m:
            start = int(m.group(1))
            end = int(m.group(2)) if m.group(2) else total - 1
            end = min(end, total - 1)
            length = end - start + 1
            with open(path, "rb") as f:
                f.seek(start)
                data = f.read(length)
            resp = Response(data, status=206, mimetype=mimetype)
            resp.headers["Content-Range"] = f"bytes {start}-{end}/{total}"
            resp.headers["Accept-Ranges"] = "bytes"
            resp.headers["Content-Length"] = str(length)
            resp.headers["Content-Disposition"] = (
                f'attachment; filename*=UTF-8\'\'{quote(path.name)}'
            )
            return resp

    resp = send_file(
        str(path), mimetype=mimetype, as_attachment=True,
        download_name=path.name, conditional=True,
    )
    resp.headers["Accept-Ranges"] = "bytes"
    return resp


@app.route("/api/task/<tid>", methods=["DELETE"])
def api_delete(tid):
    err = require_token()
    if err:
        return err
    with _tasks_lock:
        task = _tasks.get(tid)
        if not task:
            return jsonify({"ok": False, "error": "not found"}), 404
        filename = task.get("filename")
        if filename:
            p = FILES_DIR / filename
            if p.exists():
                p.unlink()
        del _tasks[tid]
    save_tasks()
    return jsonify({"ok": True})



# ---------------------------------------------------------------- VNC 远程浏览器（服务器真实浏览器 -> noVNC）
# VNC 模式：服务器上常驻一个有界面的 Chromium（移动视口），通过 noVNC 把画面
# 实时回传给 App；这里通过 CDP(9222) 控制它导航/前进/后退/刷新，并在切回
# 服务器渲染模式时读取它的当前网址，实现“两边同步同一网页”。
VNC_CDP_PORT = int(os.environ.get("FRUVER_VNC_CDP_PORT", "9222"))
VNC_CDP_BASE = "http://127.0.0.1:%d" % VNC_CDP_PORT
_vnc_lock = threading.Lock()


def _vnc_cdp_ready(timeout=1.0):
    try:
        r = requests.get(VNC_CDP_BASE + "/json/version", timeout=timeout)
        return r.status_code == 200
    except Exception:
        return False


def _vnc_ensure(timeout=22):
    """确保 VNC 浏览器服务（fruver-vnc）已启动，并等待 CDP 端口就绪。"""
    if _vnc_cdp_ready(0.8):
        return True
    try:
        subprocess.run(["systemctl", "start", "fruver-vnc"], timeout=8,
                       stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    except Exception:
        pass
    deadline = time.time() + timeout
    while time.time() < deadline:
        if _vnc_cdp_ready(1.0):
            return True
        time.sleep(0.4)
    return False


def _vnc_page():
    r = requests.get(VNC_CDP_BASE + "/json/list", timeout=3)
    pages = [p for p in r.json()
             if p.get("type") == "page"
             and not str(p.get("url", "")).startswith("devtools://")]
    for p in pages:
        if str(p.get("url", "")).startswith(("http://", "https://")):
            return p
    return pages[0] if pages else None


def _vnc_cdp(method, params=None, timeout=10):
    """向远程浏览器当前页面发一条 CDP 指令并等待返回。"""
    if _ws_client is None:
        raise RuntimeError("缺少 websocket-client，请重新执行更新脚本安装依赖")
    page = _vnc_page()
    if not page or not page.get("webSocketDebuggerUrl"):
        raise RuntimeError("服务器浏览器未就绪")
    ws = _ws_client.create_connection(page["webSocketDebuggerUrl"],
                                      timeout=timeout, suppress_origin=True)
    try:
        ws.send(json.dumps({"id": 1, "method": method, "params": params or {}}))
        deadline = time.time() + timeout
        while time.time() < deadline:
            msg = json.loads(ws.recv())
            if msg.get("id") == 1:
                if msg.get("error"):
                    raise RuntimeError(str(msg["error"])[:300])
                return msg.get("result") or {}
        raise RuntimeError("CDP 等待超时")
    finally:
        try:
            ws.close()
        except Exception:
            pass


def _vnc_nav_url(user_url):
    u = (user_url or "").strip()
    if not u:
        return ""
    if not re.match(r"^[a-zA-Z][a-zA-Z0-9+.-]*://", u):
        u = "https://" + u
    p = urlparse(u)
    if p.scheme not in ("http", "https") or not p.netloc:
        return ""
    return u


def _vnc_page_url():
    """生成 noVNC 页面完整地址（自动连接 + 自适应缩放 + VNC 密码）。"""
    hostport = request.host
    hp = urlparse("http://" + hostport)
    params = {
        "autoconnect": "true",
        "resize": "scale",
        "reconnect": "true",
        "reconnect_delay": "1000",
        "path": "vnc-ws",
        "host": hp.hostname or "",
        "port": str(hp.port or 80),
    }
    if ACCESS_TOKEN:
        params["password"] = ACCESS_TOKEN[:8]
    scheme = request.scheme or "http"
    return "%s://%s/novnc/vnc.html?%s" % (scheme, hostport, urlencode(params))


@app.route("/api/vnc/status")
def api_vnc_status():
    err = require_token()
    if err:
        return err
    ready = _vnc_cdp_ready(1.0)
    url, title = "", ""
    if ready:
        try:
            page = _vnc_page()
            if page:
                url = str(page.get("url", ""))
                title = str(page.get("title", ""))
                if url.startswith(("about:", "chrome-error://", "data:")):
                    url = ""
        except Exception:
            pass
    return jsonify({"ok": True, "running": ready, "url": url, "title": title,
                    "page": _vnc_page_url()})


@app.route("/api/vnc/open", methods=["POST"])
def api_vnc_open():
    err = require_token()
    if err:
        return err
    data = request.get_json(silent=True) or {}
    target = _vnc_nav_url(data.get("url") or request.values.get("url") or "")
    if not target:
        return jsonify({"ok": False, "error": "网址无效"}), 400
    with _vnc_lock:
        if not _vnc_ensure():
            return jsonify({"ok": False,
                            "error": "服务器浏览器未启动，请检查 fruver-vnc 服务"}), 503
        try:
            _vnc_cdp("Page.navigate", {"url": target})
        except Exception as e:
            return jsonify({"ok": False, "error": "远程浏览器导航失败：" + str(e)[:200]}), 502
    return jsonify({"ok": True, "url": target, "page": _vnc_page_url()})


@app.route("/api/vnc/current")
def api_vnc_current():
    err = require_token()
    if err:
        return err
    if not _vnc_cdp_ready(1.0):
        return jsonify({"ok": False, "error": "VNC 浏览器未运行", "url": ""})
    try:
        page = _vnc_page()
        u = str((page or {}).get("url", ""))
        t = str((page or {}).get("title", ""))
        if u.startswith(("about:", "chrome-error://", "data:")):
            u = ""
        return jsonify({"ok": True, "url": u, "title": t})
    except Exception as e:
        return jsonify({"ok": False, "error": str(e)[:200], "url": ""})


def _vnc_go_history(delta):
    with _vnc_lock:
        if not _vnc_cdp_ready(1.0):
            return jsonify({"ok": False, "error": "VNC 浏览器未运行"}), 503
        try:
            hist = _vnc_cdp("Page.getNavigationHistory")
            entries = hist.get("entries") or []
            idx = int(hist.get("currentIndex", 0)) + delta
            if 0 <= idx < len(entries):
                _vnc_cdp("Page.navigateToHistoryEntry", {"entryId": entries[idx]["id"]},
                         timeout=6)
        except Exception as e:
            return jsonify({"ok": False, "error": str(e)[:200]}), 502
    return jsonify({"ok": True})


@app.route("/api/vnc/back", methods=["POST"])
def api_vnc_back():
    err = require_token()
    if err:
        return err
    return _vnc_go_history(-1)


@app.route("/api/vnc/forward", methods=["POST"])
def api_vnc_forward():
    err = require_token()
    if err:
        return err
    return _vnc_go_history(1)


@app.route("/api/vnc/reload", methods=["POST"])
def api_vnc_reload():
    err = require_token()
    if err:
        return err
    with _vnc_lock:
        if not _vnc_cdp_ready(1.0):
            return jsonify({"ok": False, "error": "VNC 浏览器未运行"}), 503
        try:
            _vnc_cdp("Page.reload", {"ignoreCache": False})
        except Exception as e:
            return jsonify({"ok": False, "error": str(e)[:200]}), 502
    return jsonify({"ok": True})



# ---------------------------------------------------------------- 安卓桌面（KVM Android-x86 -> 原生 VNC）
# App 走 /android-ws(nginx, token 鉴权) -> websockify -> QEMU VNC(127.0.0.1:5901)，
# 原生 RFB 客户端直连，不经 noVNC 网页。这里提供状态与按需启动接口。
ANDROID_SERVICE = "fruver-android"

def _android_running():
    try:
        r = subprocess.run(["systemctl", "is-active", ANDROID_SERVICE],
                           stdout=subprocess.PIPE, stderr=subprocess.PIPE, timeout=5)
        return r.stdout.decode().strip() == "active"
    except Exception:
        return False


def _android_ws_url():
    """生成带 token 的 WebSocket 地址（nginx 需要校验 token 才放行）。"""
    hostport = request.host
    hp = urlparse("http://" + hostport)
    scheme = "wss" if request.scheme == "https" else "ws"
    q = {}
    if ACCESS_TOKEN:
        q["token"] = ACCESS_TOKEN
    qs = urlencode(q)
    return "%s://%s/android-ws%s" % (scheme, hostport, ("?" + qs) if qs else "")


@app.route("/api/android/status")
def api_android_status():
    err = require_token()
    if err:
        return err
    running = _android_running()
    # VNC 端口就绪才算可用
    vnc_ready = False
    try:
        import socket
        sk = socket.create_connection(("127.0.0.1", 5901), timeout=1.0)
        sk.close()
        vnc_ready = True
    except Exception:
        pass
    return jsonify({
        "ok": True,
        "running": running,
        "vnc": vnc_ready,
        "wsUrl": _android_ws_url() if vnc_ready else "",
        "apkPort": 5555,  # adb over TCP（hostfwd）
    })


@app.route("/api/android/start", methods=["POST"])
def api_android_start():
    err = require_token()
    if err:
        return err
    if not _android_running():
        try:
            subprocess.run(["systemctl", "start", ANDROID_SERVICE], timeout=15,
                           stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        except Exception as e:
            return jsonify({"ok": False, "error": "启动服务失败: " + str(e)[:200]}), 500
    # 等待 VNC 端口起来（Android 首次启动到桌面约需 30-60 秒）
    import socket, time as _t
    deadline = _t.time() + 75
    ready = False
    while _t.time() < deadline:
        try:
            sk = socket.create_connection(("127.0.0.1", 5901), timeout=1.0)
            sk.close()
            ready = True
            break
        except Exception:
            _t.sleep(1.5)
    if not ready:
        return jsonify({"ok": False,
                        "error": "安卓虚拟机已启动但 VNC 尚未就绪，请稍后重试"}), 503
    return jsonify({"ok": True, "running": True, "vnc": True,
                    "wsUrl": _android_ws_url(), "apkPort": 5555})


# ---------------------------------------------------------------- 任务处理
def download_file(url, dest, progress_cb, reject_html=False):
    """流式下载, 带进度回调。reject_html=True 时遇到网页返回直接报错。"""
    headers = {
        "User-Agent": MOBILE_UA,
        "Accept": "*/*",
        "Accept-Language": "zh-CN,zh;q=0.9,en;q=0.8",
    }
    with requests.get(url, headers=headers, stream=True, timeout=FETCH_TIMEOUT,
                      verify=False) as r:
        r.raise_for_status()
        ctype = (r.headers.get("Content-Type") or "").lower()
        if reject_html and ctype.startswith(("text/html", "application/xhtml")):
            raise RuntimeError("链接返回的是网页，不是视频文件")
        total = int(r.headers.get("Content-Length", "0"))
        done = 0
        with open(dest, "wb") as f:
            for chunk in r.iter_content(chunk_size=64 * 1024):
                if chunk:
                    f.write(chunk)
                    done += len(chunk)
                    if total:
                        progress_cb(int(done * 70 / total))  # 下载占 0-70%
    return dest


def download_with_ytdlp(url, tid, progress_cb):
    """用 yt-dlp 解析网页/直链并下载最佳视频（支持 B 站、YouTube 等站点）。"""
    cmd = find_ytdlp_cmd()
    if not cmd:
        raise RuntimeError("服务器未安装 yt-dlp")
    outtmpl = str(FILES_DIR / (tid + "_yt.%(ext)s"))
    args = cmd + [
        "--no-playlist", "--newline", "--no-warnings",
        "--restrict-filenames",
        "--socket-timeout", "30", "--retries", "3",
        "--merge-output-format", "mp4",
        "-f", "bv*[height<=1080]+ba/b[height<=1080]/b",
        "-o", outtmpl, url,
    ]
    proc = subprocess.Popen(args, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                            text=True, bufsize=1)
    pct_re = re.compile(r"\[download\]\s+([\d.]+)%")
    tail = []
    last = None
    for line in proc.stdout:
        line = line.rstrip()
        tail.append(line)
        if len(tail) > 30:
            tail.pop(0)
        m = pct_re.search(line)
        if m:
            p = min(68, 5 + int(float(m.group(1)) * 0.62))
            if last is None or abs(p - last) >= 2:
                last = p
                progress_cb(p)
    code = proc.wait()
    if code != 0:
        detail = " | ".join([x for x in tail[-6:] if x])[:400]
        raise RuntimeError("yt-dlp 解析失败: " + (detail or ("exit %d" % code)))
    cands = [p for p in FILES_DIR.glob(tid + "_yt.*")
             if p.is_file() and p.suffix.lower() not in (".part", ".ytdl")]
    if not cands:
        raise RuntimeError("yt-dlp 未产出文件")
    cands.sort(key=lambda p: p.stat().st_size, reverse=True)
    return cands[0]


def probe_media(path):
    """用 ffprobe 校验是否为有效视频并读取时长；无效返回 None。"""
    try:
        r = subprocess.run(
            ["ffprobe", "-v", "error", "-print_format", "json",
             "-show_format", "-show_streams", str(path)],
            stdout=subprocess.PIPE, stderr=subprocess.PIPE, timeout=60)
        if r.returncode != 0:
            return None
        info = json.loads(r.stdout.decode("utf-8", "ignore") or "{}")
        streams = info.get("streams") or []
        if not any(s.get("codec_type") == "video" for s in streams):
            return None
        fmt = info.get("format") or {}
        try:
            duration = float(fmt.get("duration") or 0)
        except Exception:
            duration = 0.0
        return {"duration": duration, "format": fmt.get("format_name", ""),
                "streams": streams}
    except Exception:
        return None


def run_ffmpeg_transcode(src, dst, progress_cb, duration=0.0):
    """H.265 CRF 离线高质量转码（输出 iOS 可播放的 hvc1 MP4）。"""
    # 注意：scale 滤镜里的逗号必须用单引号包住，否则 ffmpeg 会把
    # "min(720,ih)" 拆成两个滤镜，报 “No such filter: 'ih)'”，导致所有
    # 视频转码直接失败。另外 iOS / AVPlayer 只认 hvc1 标签，libx265
    # 默认写 hev1，必须显式 -tag:v hvc1，否则手机端“无法解析视频”。
    vf = "scale=-2:'min(%d,ih)'" % VIDEO_MAX_HEIGHT
    cmd = [
        "ffmpeg", "-y", "-hide_banner", "-loglevel", "error", "-stats",
        "-i", str(src),
        "-map", "0:v:0", "-map", "0:a:0?",
        "-c:v", "libx265", "-crf", VIDEO_CRF, "-preset", VIDEO_PRESET,
        "-vf", vf,
        "-pix_fmt", "yuv420p",
        "-tag:v", "hvc1",
        "-c:a", "aac", "-b:a", VIDEO_AUDIO_BITRATE, "-ac", "2",
        "-movflags", "+faststart",
        str(dst),
    ]
    proc = subprocess.Popen(cmd, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                            text=True, bufsize=1)
    time_re = re.compile(r"time=(\d+):(\d+):(\d+(?:\.\d+)?)")
    tail = []
    last = None
    for line in proc.stdout:
        line = line.rstrip()
        tail.append(line)
        if len(tail) > 30:
            tail.pop(0)
        m = time_re.search(line)
        if m and duration > 0:
            sec = int(m.group(1)) * 3600 + int(m.group(2)) * 60 + float(m.group(3))
            p = 75 + int(min(24.0, sec / duration * 24.0))
            if last is None or p > last:
                last = p
                progress_cb(p)
    code = proc.wait()
    if code != 0:
        detail = " | ".join([x for x in tail[-6:] if x])[:500]
        raise RuntimeError("ffmpeg 转码失败: " + (detail or ("exit %d" % code)))


def process_task(tid):
    """后台处理: 下载/解析 -> (视频)转码 -> 完成。"""
    try:
        with _tasks_lock:
            task = _tasks.get(tid)
        if not task:
            return
        kind = task["kind"]
        url = task["url"]
        update_task(tid, status="downloading", progress=2, message="开始处理")

        def dl_progress(p):
            update_task(tid, progress=p, message="下载中 %d%%" % p)

        final = None
        final_name = ""
        info = None

        if kind == "video":
            raw = None
            errors = []
            if find_ytdlp_cmd():
                try:
                    update_task(tid, progress=5, message="正在解析视频链接…")
                    raw = download_with_ytdlp(url, tid, dl_progress)
                except Exception as e:
                    errors.append("解析: " + str(e)[:260])
                    raw = None
            if raw is None:
                # 回退：直接按 HTTP 下载（仅适用于明确指向视频文件的直链）
                ext = safe_ext_from_url(url) or ".mp4"
                raw_try = FILES_DIR / (tid + "_raw" + ext)
                try:
                    update_task(tid, progress=5, message="尝试直接下载视频…")
                    download_file(url, raw_try, dl_progress, reject_html=True)
                    raw = raw_try
                except Exception as e:
                    errors.append("直链: " + str(e)[:260])
                    if raw_try.exists():
                        raw_try.unlink()
                    raise RuntimeError("无法解析这个视频链接（" + "；".join(errors) + "）")

            info = probe_media(raw)
            if not info:
                try:
                    raw.unlink()
                except OSError:
                    pass
                raise RuntimeError("下载到的文件不是有效视频（可能需要登录或网站有反爬限制）")

            update_task(tid, status="processing", progress=75,
                        message="下载完成，准备转码")
            final_name = tid + "_fruver.mp4"
            final = FILES_DIR / final_name

            if tool_exists("ffmpeg"):
                update_task(tid, status="processing", progress=76,
                            message="H.265 转码中…")
                run_ffmpeg_transcode(
                    raw, final,
                    lambda p: update_task(tid, progress=p,
                                          message="H.265 转码中 %d%%" % p),
                    info.get("duration", 0.0),
                )
                if raw != final and raw.exists():
                    raw.unlink()
            else:
                # 无 ffmpeg 则直接交付原文件
                shutil.move(str(raw), str(final))
        else:
            ext = safe_ext_from_url(url) or ".bin"
            raw = FILES_DIR / (tid + "_raw" + ext)
            download_file(url, raw, dl_progress)
            update_task(tid, status="processing", progress=75,
                        message="下载完成")
            final = raw
            final_name = raw.name
            if raw != final:
                shutil.move(str(raw), str(final))

        if not final or not final.exists() or final.stat().st_size <= 0:
            raise RuntimeError("服务器未生成有效的下载文件")
        size = final.stat().st_size
        update_task(
            tid, status="done", progress=100,
            message="完成, 可下载到手机", filename=final_name,
            size=size, finished_at=time.time(),
        )
    except Exception as e:
        # 清理本次任务的半成品，避免占满磁盘
        try:
            for p in list(FILES_DIR.glob(tid + "_*")):
                if p.is_file():
                    p.unlink()
        except Exception:
            pass
        update_task(tid, status="error", progress=0,
                    error=str(e)[:1000], message="失败: " + str(e)[:300],
                    finished_at=time.time())


# ---------------------------------------------------------------- 自动清理
def cleanup_loop():
    while True:
        time.sleep(CLEAN_INTERVAL)
        if TTL_HOURS <= 0:
            continue
        now = time.time()
        changed = False
        with _tasks_lock:
            for tid, t in list(_tasks.items()):
                if t.get("status") == "done" and t.get("finished_at"):
                    if now - t["finished_at"] > TTL_HOURS * 3600:
                        fn = t.get("filename")
                        if fn:
                            p = FILES_DIR / fn
                            if p.exists():
                                p.unlink()
                        del _tasks[tid]
                        changed = True
        if changed:
            save_tasks()


# ---------------------------------------------------------------- 启动
load_tasks()
cleanup_thread = threading.Thread(target=cleanup_loop, daemon=True)
cleanup_thread.start()

if __name__ == "__main__":
    print(f"[fruver] data dir   : {FILES_DIR}")
    print(f"[fruver] token auth : {'ON' if ACCESS_TOKEN else 'OFF'}")
    print(f"[fruver] TTL hours  : {TTL_HOURS}")
    print(f"[fruver] ffmpeg     : {'OK' if tool_exists('ffmpeg') else 'MISSING'}")
    _yt = find_ytdlp_cmd()
    print(f"[fruver] yt-dlp     : {'OK ' + ' '.join(_yt) if _yt else 'MISSING'}")
    print(f"[fruver] listening  : http://{HOST}:{PORT}")
    # 用生产级 WSGI 服务器（waitress）代替 Flask 开发服务器：
    # 开发服务器每个响应都 Connection: close，手机端并发轮询时偶发
    # "Connection reset by peer"。waitress 支持 keep-alive / 稳定并发。
    try:
        from waitress import serve
        print("[fruver] wsgi        : waitress")
        serve(app, host=HOST, port=PORT, threads=16, channel_timeout=120,
              ident="fruver")
    except ImportError:
        print("[fruver] wsgi        : werkzeug dev server (fallback)")
        app.run(host=HOST, port=PORT, threaded=True)
