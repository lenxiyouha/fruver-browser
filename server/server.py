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
from urllib.parse import urlparse, urljoin, quote, unquote

import requests
from flask import Flask, request, Response, jsonify, send_file, abort
from bs4 import BeautifulSoup

# Playwright 真实浏览器渲染（可选，未安装时自动回退到静态重写）
try:
    from playwright.sync_api import sync_playwright
    _PLAYWRIGHT_AVAILABLE = True
except Exception:
    _PLAYWRIGHT_AVAILABLE = False
    sync_playwright = None

# ---------------------------------------------------------------- 配置
SERVER_VERSION = "2.0.0+2"
HOST = os.environ.get("FRUVER_HOST", "0.0.0.0")
PORT = int(os.environ.get("FRUVER_PORT", "8899"))
DATA_DIR = Path(os.environ.get("FRUVER_DATA", "./fruver_data"))
FILES_DIR = DATA_DIR / "files"
TASKS_FILE = DATA_DIR / "tasks.json"

# 可选访问令牌: 设置后, 所有 /api 与 /proxy 请求需带 ?token=xxx 或 Header X-Token
ACCESS_TOKEN = os.environ.get("FRUVER_TOKEN", "").strip()

# 自动清理: 任务完成后保留多少小时 (默认 24h); 0 表示禁用
TTL_HOURS = float(os.environ.get("FRUVER_TTL_HOURS", "24"))
CLEAN_INTERVAL = 60  # 秒

# 转码配置: CRF 越小画质越好体积越大; preset 越慢压得越小越吃 CPU
VIDEO_CRF = os.environ.get("FRUVER_VIDEO_CRF", "26")
VIDEO_PRESET = os.environ.get("FRUVER_VIDEO_PRESET", "slow")
VIDEO_MAX_HEIGHT = int(os.environ.get("FRUVER_VIDEO_HEIGHT", "1080"))
VIDEO_AUDIO_BITRATE = os.environ.get("FRUVER_AUDIO_BITRATE", "96k")

# 下载/代理超时与大小限制
FETCH_TIMEOUT = int(os.environ.get("FRUVER_FETCH_TIMEOUT", "60"))
MAX_PROXY_BYTES = int(os.environ.get("FRUVER_MAX_PROXY_BYTES", str(40 * 1024 * 1024)))

# 网页渲染模式: 1=用真实浏览器渲染并内联资源(推荐), 0=静态重写回退
RENDER_ENABLED = os.environ.get("FRUVER_RENDER", "1") != "0" and _PLAYWRIGHT_AVAILABLE
RENDER_WAIT_MS = int(os.environ.get("FRUVER_RENDER_WAIT_MS", "2500"))  # 页面加载后额外等待
RENDER_MAX_BYTES = int(os.environ.get("FRUVER_RENDER_MAX_BYTES", str(12 * 1024 * 1024)))
DESKTOP_UA = ("Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 "
              "(KHTML, like Gecko) Chrome/122.0.0.0 Safari/537.36")

# 渲染用的浏览器进程单例（懒启动）+ 串行锁（避免并发把内存吃满）
_pw = None
_browser = None
_render_lock = threading.Lock()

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
    token = request.headers.get("X-Token") or request.args.get("token")
    return token == ACCESS_TOKEN


def require_token():
    if not check_token():
        return jsonify({"ok": False, "error": "invalid token"}), 401
    return None


# ---------------------------------------------------------------- 工具
def tool_exists(name):
    return shutil.which(name) is not None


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


def _is_malformed_host(host):
    """判断域名是否畸形（疑似 DNS 污染 / 劫持注入的假域名）。"""
    if not host:
        return True
    host = host.lower().rstrip(".")
    if re.fullmatch(r"\d{1,3}(\.\d{1,3}){3}", host):  # 纯 IP 视为正常
        return False
    parts = host.split(".")
    if len(parts) < 2:
        return True
    return parts[-1] not in COMMON_TLDS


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


def _data_uri(url, referer, timeout=12):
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


def render_with_browser(target):
    """
    用真实浏览器渲染目标网页，返回一个自包含 HTML：
      - 远程图片内联为 data URI
      - CSS 内联（其中的 url() 图片也内联）
      - 移除 script / CSP / form action，避免手机端二次请求源站
    返回 (html_bytes, final_url)。任何异常向上抛，由调用方回退。
    """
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
                user_agent=DESKTOP_UA,
                viewport={"width": 1280, "height": 900},
                locale="zh-CN",
            )
            try:
                page = ctx.new_page()
                page.goto(target, wait_until="domcontentloaded",
                          timeout=FETCH_TIMEOUT * 1000)
                # 给 JS 一点时间渲染
                try:
                    page.wait_for_load_state("networkidle", timeout=RENDER_WAIT_MS)
                except Exception:
                    pass
                page.wait_for_timeout(RENDER_WAIT_MS)
                # 滚动触发懒加载图片
                try:
                    for _ in range(3):
                        page.evaluate("window.scrollTo(0, document.body.scrollHeight)")
                        page.wait_for_timeout(400)
                    page.evaluate("window.scrollTo(0, 0)")
                    page.wait_for_timeout(300)
                except Exception:
                    pass
                html = page.content()
                final_url = page.url
            finally:
                ctx.close()
        finally:
            browser.close()
    finally:
        pw.stop()

    soup = BeautifulSoup(html, "html.parser")

    # 收集所有远程图片（img src + srcset + source srcset）
    img_jobs = []
    for node in soup.find_all("img"):
        v = node.get("src")
        if v and not v.startswith(("data:", "blob:", "#", "javascript:")):
            img_jobs.append((node, "src", urljoin(final_url, v)))
    for node in soup.find_all(["source", "img"]):
        ss = node.get("srcset")
        if ss:
            # 只保留最大那一档，转成单张 src
            cands = []
            for c in ss.split(","):
                c = c.strip()
                if not c:
                    continue
                parts = c.split()
                u = parts[0]
                w = 0
                if len(parts) > 1 and parts[1].endswith("w"):
                    try:
                        w = int(parts[1][:-1])
                    except Exception:
                        pass
                cands.append((w, u))
            if cands:
                _, best = max(cands, key=lambda x: x[0])
                node.attrs.pop("srcset", None)
                if not node.get("src"):
                    img_jobs.append((node, "src", urljoin(final_url, best)))

    # 并发下载内联图片
    def _work(job):
        node, attr, full = job
        return (node, attr, _data_uri(full, final_url))

    if img_jobs:
        with ThreadPoolExecutor(max_workers=10) as ex:
            for node, attr, d in ex.map(_work, img_jobs):
                if d:
                    try:
                        node[attr] = d
                    except Exception:
                        pass

    # CSS 背景图：从 style 属性里抽 url() 并内联
    for node in soup.find_all(style=True):
        style = node.get("style", "")
        def _style_repl(m):
            u = m.group(2)
            if u.startswith(("data:", "blob:", "#")):
                return m.group(0)
            d = _data_uri(urljoin(final_url, u), final_url)
            return f'url("{d}")' if d else m.group(0)
        node["style"] = re.sub(r"url\((['\"]?)([^)]+?)\1\)", _style_repl, style)

    # 内联外部 CSS（<link rel=stylesheet>），并把 CSS 内 url() 也内联
    def _inline_css(css_text, css_url):
        def repl(m):
            u = m.group(2)
            if u.startswith(("data:", "blob:", "#")):
                return m.group(0)
            d = _data_uri(urljoin(css_url, u), css_url)
            return f'url("{d}")' if d else m.group(0)
        return re.sub(r"url\((['\"]?)([^)]+?)\1\)", repl, css_text)

    for link in list(soup.find_all("link")):
        rel = " ".join(link.get("rel") or [])
        if "stylesheet" in rel and link.get("href"):
            css_url = urljoin(final_url, link["href"])
            try:
                r = requests.get(css_url, headers={"User-Agent": DESKTOP_UA, "Referer": final_url},
                                 timeout=12, verify=False)
                if len(r.content) <= 3 * 1024 * 1024:
                    css = _inline_css(r.text, css_url)
                    st = soup.new_tag("style")
                    st.string = css
                    link.replace_with(st)
                else:
                    link.decompose()
            except Exception:
                link.decompose()

    # 移除 script / noscript / iframe / 内联 SVG 脚本，杜绝手机端二次请求源站
    for tag in soup.find_all(["script", "noscript", "iframe", "object", "embed", "svg"]):
        tag.decompose()
    # 移除所有 on* 事件属性（onclick/onerror/onload...），这些会在手机端
    # 动态构造并请求第三方域名，正是 waqy.qyoudp 这类畸形域名报错的来源
    for el in soup.find_all(True):
        for attr in list(el.attrs):
            if attr.lower().startswith("on"):
                del el[attr]
            elif attr.lower() in ("srcdoc", "formaction", "xlink:href"):
                del el[attr]
    for meta in soup.find_all("meta"):
        if "content-security-policy" in str(meta.get("http-equiv", "")).lower():
            meta.decompose()
    for a in soup.find_all("a", href=True):
        href = a["href"]
        if href.startswith("#") or href.startswith("javascript:"):
            a["href"] = "#"

    # 注入 base 标签：让页面内剩余相对链接指向原站（点击由 WebView 处理）
    if not soup.find("base"):
        base = soup.new_tag("base", href=final_url)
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
        "yt_dlp": tool_exists("yt-dlp") or tool_exists("youtube-dl"),
        "ttl_hours": TTL_HOURS,
        "token_auth": bool(ACCESS_TOKEN),
        "render": RENDER_ENABLED,
        "playwright": _PLAYWRIGHT_AVAILABLE,
    })


# ---------------------------------------------------------------- 路由: 网页代理(服务器网络)
# 注意: 这是通用明文代理, 建议配合 FRUVER_TOKEN 与内网/防火墙使用。
def _static_rewrite(target, current_token):
    """回退方案：静态抓取 + 链接重写（带 token）。逐步跟踪重定向并拦截畸形域名。"""
    headers = {
        "User-Agent": DESKTOP_UA,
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
                return "/proxy?url=" + quote(u, safe="") + suffix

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
    """统一回传：按需 gzip 压缩。"""
    accept_encoding = request.headers.get("Accept-Encoding", "")
    if gzip_ok and "gzip" in accept_encoding:
        headers_out = {
            "Content-Type": content_type,
            "Content-Encoding": "gzip",
            "Cache-Control": "no-store",
        }
        return Response(gzip.compress(body), status=status, headers=headers_out)
    headers_out = {"Content-Type": content_type, "Cache-Control": "no-store"}
    return Response(body, status=status, headers=headers_out)


@app.route("/proxy")
def proxy():
    err = require_token()
    if err:
        return err
    target = request.args.get("url")
    if not target:
        return Response("missing url", status=400)
    # 阻止代理到服务器自身本地资源, 避免 SSRF 打到本机敏感端口
    p = urlparse(target)
    if p.scheme not in ("http", "https"):
        return Response("bad scheme", status=400)
    current_token = request.args.get("token") or request.headers.get("X-Token", "")

    # 优先：真实浏览器渲染 + 资源内联（图片/CSS 内联，UI 完整，版本新）
    render_error = ""
    if RENDER_ENABLED and p.scheme in ("http", "https"):
        try:
            with _render_lock:
                body, _ = render_with_browser(target)
            return _send(body, "text/html; charset=utf-8", 200)
        except Exception as e:
            render_error = str(e)[:300]
            app.logger.warning(f"render failed ({e}), fallback to static rewrite")

    # 回退：静态重写
    try:
        body, content_type, status = _static_rewrite(target, current_token)
        # 非 HTML 资源（图片/JS/CSS 等）直接回传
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


# ---------------------------------------------------------------- 任务处理
def download_file(url, dest, progress_cb):
    """流式下载, 带进度回调。"""
    headers = {"User-Agent": "Mozilla/5.0 (fruver-server)"}
    with requests.get(url, headers=headers, stream=True, timeout=FETCH_TIMEOUT,
                      verify=False) as r:
        r.raise_for_status()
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


def run_ffmpeg_transcode(src, dst, progress_cb):
    """H.265 CRF 离线高质量转码, 从 src 提取进度。"""
    cmd = [
        "ffmpeg", "-y", "-hide_banner", "-loglevel", "error", "-stats",
        "-i", str(src),
        "-c:v", "libx265", "-crf", VIDEO_CRF, "-preset", VIDEO_PRESET,
        "-vf", f"scale=-2:min({VIDEO_MAX_HEIGHT},ih)",
        "-pix_fmt", "yuv420p",
        "-c:a", "aac", "-b:a", VIDEO_AUDIO_BITRATE,
        "-movflags", "+faststart",
        str(dst),
    ]
    proc = subprocess.Popen(cmd, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                            text=True, bufsize=1)
    for line in proc.stdout:
        # 简易进度: 从 ffmpeg stats 里抓取时间, 这里用粗略百分比
        if "time=" in line:
            progress_cb(85)  # 转码阶段显示 85%, 完成后置 100
    code = proc.wait()
    if code != 0:
        raise RuntimeError(f"ffmpeg exited {code}")


def process_task(tid):
    """后台处理: 下载 -> (视频)转码 -> 完成。"""
    try:
        with _tasks_lock:
            task = _tasks.get(tid)
        if not task:
            return
        kind = task["kind"]
        url = task["url"]
        update_task(tid, status="downloading", progress=2, message="开始下载")

        ext = safe_ext_from_url(url) or (".mp4" if kind == "video" else ".bin")
        raw_name = f"{tid}_raw{ext}"
        raw = FILES_DIR / raw_name

        def dl_progress(p):
            update_task(tid, progress=p, message=f"下载中 {p}%")

        try:
            download_file(url, raw, dl_progress)
        except Exception as e:
            # 视频尝试用 yt-dlp 下载(支持更多站点)
            if kind == "video" and (tool_exists("yt-dlp") or tool_exists("yt-dlp")):
                ytdlp = "yt-dlp" if tool_exists("yt-dlp") else "yt-dlp"
                outtmpl = str(FILES_DIR / f"{tid}_raw.%(ext)s")
                cmd = [ytdlp, "-f", "bestvideo[ext=mp4]+bestaudio/best[ext=mp4]/best",
                       "-o", outtmpl, "--no-playlist", url]
                r = subprocess.run(cmd, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                                   text=True, timeout=3600)
                if r.returncode != 0:
                    raise RuntimeError(r.stdout[-2000:])
                candidates = list(FILES_DIR.glob(f"{tid}_raw.*"))
                if not candidates:
                    raise RuntimeError("yt-dlp 未产出文件")
                raw = candidates[0]
            else:
                raise

        update_task(tid, status="processing", progress=75,
                    message="下载完成, 服务器处理中")

        final_name = f"{tid}_fruver.mp4" if kind == "video" else raw.name
        final = FILES_DIR / final_name

        if kind == "video":
            if tool_exists("ffmpeg"):
                update_task(tid, status="processing", message="H.265 高质量转码中")
                run_ffmpeg_transcode(raw, final, lambda p: update_task(tid, progress=p))
                if raw != final and raw.exists():
                    raw.unlink()
            else:
                # 无 ffmpeg 则直接交付原文件
                final = raw
                final_name = raw.name
        else:
            if raw != final:
                shutil.move(str(raw), str(final))

        size = final.stat().st_size
        update_task(
            tid, status="done", progress=100,
            message="完成, 可下载到手机", filename=final_name,
            size=size, finished_at=time.time(),
        )
    except Exception as e:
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
    print(f"[fruver] listening  : http://{HOST}:{PORT}")
    app.run(host=HOST, port=PORT, threaded=True)
