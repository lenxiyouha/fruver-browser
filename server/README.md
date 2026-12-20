# fruver server

fruver browser 的服务器端中转服务。手机通过 App 输入本机 IP 连接。

## 1. 安装依赖

```bash
# Debian / Ubuntu
sudo apt update
sudo apt install -y python3 python3-pip python3-venv ffmpeg
python3 -m venv .venv
.venv/bin/pip install -r requirements.txt
.venv/bin/playwright install chromium
```

> `ffmpeg` 用于视频转码，必须安装。YouTube 等站点依赖 `yt-dlp`（已在 requirements 中）。
> `playwright + chromium` 用于**真实浏览器渲染网页**（解决图片/CSS/UI 问题），强烈建议安装；未安装时会自动回退到静态重写模式。

## 网页渲染模式（v2）

服务器网络模式默认用真实无头浏览器渲染页面，把图片/CSS **内联成 data URI** 后回传，
因此图片一定能显示、JS 已执行、UI 完整，且手机端零二次请求、省流量。

| 环境变量 | 默认值 | 说明 |
|---|---|---|
| `FRUVER_RENDER` | `1` | 设为 `0` 关闭渲染，回退静态重写 |
| `FRUVER_RENDER_WAIT_MS` | `2500` | 渲染后额外等待毫秒数（慢站点可调大） |
| `FRUVER_RENDER_MAX_BYTES` | `12582912` | 渲染页大小上限 |

> 注意：若用 systemd 部署，需在 service 里加
> `Environment=PLAYWRIGHT_BROWSERS_PATH=<server目录>/.pw-browsers`，
> 并确保 playwright 浏览器装在同一路径。升级脚本 `update.sh` 会自动处理。

## 2. 启动

```bash
python3 server.py
```

默认监听 `0.0.0.0:8899`。

## 3. 环境变量（可选）

| 变量 | 默认值 | 说明 |
|---|---|---|
| `FRUVER_PORT` | `8899` | 监听端口 |
| `FRUVER_DATA` | `./fruver_data` | 数据/文件目录 |
| `FRUVER_TOKEN` | 空 | 访问令牌，设置后客户端需填同一令牌 |
| `FRUVER_TTL_HOURS` | `24` | 任务完成后自动删除文件的小时数，`0` 禁用 |
| `FRUVER_VIDEO_CRF` | `26` | 画质，越小越清晰越大（18-28） |
| `FRUVER_VIDEO_PRESET` | `slow` | 编码速度，越慢越小（fast/medium/slow） |
| `FRUVER_VIDEO_HEIGHT` | `1080` | 视频最高分辨率 |
| `FRUVER_AUDIO_BITRATE` | `96k` | 音频码率 |

带令牌启动示例：

```bash
FRUVER_TOKEN=mysecret FRUVER_TTL_HOURS=12 python3 server.py
```

## 4.  systemd 后台运行（可选）

```ini
# /etc/systemd/system/fruver.service
[Unit]
Description=fruver browser server
After=network.target

[Service]
WorkingDirectory=/opt/fruver/server
Environment=FRUVER_TOKEN=mysecret
ExecStart=/usr/bin/python3 server.py
Restart=always

[Install]
WantedBy=multi-user.target
```

```bash
sudo systemctl daemon-reload
sudo systemctl enable --now fruver
```

## 5. API 一览

- `GET /health` — 连接测试
- `GET /proxy?url=<encoded>` — 服务器网络网页（抓取+重写+gzip）
- `POST /api/task` JSON `{url, kind:"video"|"file", options:{}}` — 提交任务
- `GET /api/task/<id>` — 查进度
- `GET /api/task/<id>/file` — 下载（支持 Range 断点续传）
- `DELETE /api/task/<id>` — 删除
- `GET /api/tasks` — 列表

> 安全提示：`/proxy` 是通用代理，公网部署时务必设置 `FRUVER_TOKEN` 并用防火墙限制来源 IP，避免被当作开放代理滥用。
