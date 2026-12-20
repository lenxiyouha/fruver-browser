# fruver server

fruver browser 的服务器端中转服务（v2.2.0+5）。手机通过 App 输入服务器 IP 连接。

- **服务器网络**：真实浏览器渲染 + 资源按需代理 + gzip，默认按**移动端布局**（手机 UA + 390 宽视口）抓取，省流量。
- **VNC 模式**：在服务器上运行一个有界面的 Chromium（移动端竖屏 500x760），画面通过 noVNC 实时回传到 App，可直接操作服务器浏览器；切回「服务器网络」时自动同步远程浏览器当前网页。

## 1. 一键部署

把 `setup.sh`、`server.py`、`vnc_daemon.py`、`requirements.txt` 放在同一目录，然后：

```bash
sudo bash setup.sh
```

升级已有部署只需：

```bash
sudo bash fruver-update.sh
```

脚本会自动安装：Python 依赖、Playwright Chromium、`xvfb`、`x11vnc`、`novnc`、`websockify`、`nginx`（用于在同一个对外端口上分流 `/vnc-ws` 与 `/novnc/`），并创建 `fruver.service` 与 `fruver-vnc.service` 两个 systemd 服务。

## 2. 端口结构

```
App ──> 服务器 8899 (nginx)
          ├─ /vnc-ws  ──> websockify 127.0.0.1:6080 ──> x11vnc 127.0.0.1:5900 (Xvfb :99 + Chromium 500x760)
          ├─ /novnc/  ──> /usr/share/novnc 静态页面
          └─ 其他     ──> fruver Flask 127.0.0.1:8898 (server.py)
```

- `fruver-vnc.service` 管理 Xvfb + Chromium + x11vnc + websockify；Chromium 开启 CDP 127.0.0.1:9222，供 Flask 控制导航/前进/后退/刷新和读取当前网址。
- VNC 密码为 `FRUVER_TOKEN` 的前 8 位（token 为空则无密码）；x11vnc/websockify 只监听 127.0.0.1。

## 3. 网页渲染（服务器网络）

- 用无头 Chromium（移动 UA、390x844 视口、`is_mobile`）渲染页面，图片/CSS/字体改写为服务器代理链接按需加载，移除脚本，gzip 回传。
- 渲染结果与子资源均有 5 分钟内存缓存。

| 环境变量 | 默认值 | 说明 |
|---|---|---|
| `FRUVER_RENDER` | `1` | 设为 `0` 关闭渲染，回退静态重写 |
| `FRUVER_RENDER_WAIT_MS` | `800` | 渲染后额外等待毫秒数 |
| `FRUVER_RENDER_MAX_BYTES` | `12582912` | 渲染页大小上限 |
| `FRUVER_VNC_W` / `FRUVER_VNC_H` | `500` / `760` | VNC 画面尺寸 |
| `FRUVER_TOKEN` | 空 | 访问令牌（同时作为 VNC 密码） |

## 4. 视频下载 / 转码

- 视频任务优先用 `yt-dlp` 解析页面链接（YouTube、B 站等，也能处理直链），解析失败再回退直接 HTTP 下载，并校验返回内容确实是视频文件。
- 用 `ffmpeg` 转码为 H.265（`libx265`，CRF 26，默认最高 720p，`-tag:v hvc1` 保证 iPhone 可播放），音频 AAC，`+faststart`，手机边下边存后本地播放。
- 常见报错：网站返回 412/需要登录时，服务端会被站点反爬拦截，可换该视频的直链或换其他来源；确认 `ffmpeg`、`ffprobe`、`yt-dlp` 均已安装（`/health` 里 `ffmpeg` 与 `yt_dlp` 应为 `true`）。
- 之前的版本因 `scale` 滤镜引号写法错误（ffmpeg 报 `No such filter: 'ih)'`）以及 `hev1` 标签问题，导致所有视频转码失败或 iPhone 无法播放，v2.1.1+5 已修复。
- 服务器网络模式下，页面里的原生 `<video>/<source>` 地址改为走服务器代理；`raw=1` 资源支持 HTTP Range（206 流式转发，nginx 需显式转发 `Range` 头），因此直接指向 mp4 的网页可在手机端播放。
- YouTube/B 站等 JS 播放器在“移除脚本”的静态渲染页里无法播放。App 从 VNC 模式切回时若当前网址是视频页面，会自动提交视频解析/转码任务，完成后在 App 本地播放器播放。

## 5. 环境变量

| 变量 | 默认值 | 说明 |
|---|---|---|
| `FRUVER_HOST` / `FRUVER_PORT` | `0.0.0.0` / `8899` | 监听地址（有 nginx 分流时用 `127.0.0.1:8898`） |
| `FRUVER_DATA` | `./fruver_data` | 数据/文件目录（VNC 浏览器配置在 `vnc_profile/`） |
| `FRUVER_TOKEN` | 空 | 访问令牌，设置后客户端需填同一令牌 |
| `FRUVER_TTL_HOURS` | `24` | 任务完成后自动删除文件的小时数，`0` 禁用 |
| `FRUVER_VIDEO_CRF` | `26` | 画质，越小越清晰越大（18-28） |
| `FRUVER_VIDEO_PRESET` | `medium` | 编码速度，越慢越小（CPU 弱建议 `fast`） |
| `FRUVER_VIDEO_HEIGHT` | `720` | 视频最高分辨率 |

## 6. API 一览

- `GET /health` — 连接测试（含 `vnc` 字段：是否安装了 VNC 组件）
- `GET /proxy?u=<base64url 目标地址>` — 服务器网络网页（兼容 `url=`）
- `POST /api/task` — 提交下载/转码任务
- `GET /api/task/<id>` / `DELETE /api/task/<id>` / `GET /api/tasks`
- `GET /api/task/<id>/file` — 下载（支持 Range）
- `GET /api/vnc/status` — VNC 浏览器状态 + noVNC 页面地址
- `POST /api/vnc/open` `{url}` — 远程浏览器打开网址，返回 noVNC 页面地址
- `GET /api/vnc/current` — 远程浏览器当前网址（切回渲染模式时同步）
- `POST /api/vnc/back` / `forward` / `reload`

## 7. 排障

```bash
systemctl status fruver fruver-vnc
journalctl -u fruver -n 50 --no-pager
journalctl -u fruver-vnc -n 50 --no-pager
cat <server目录>/fruver_data/vnc_logs/chromium.log
```

> 安全提示：公网部署务必设置 `FRUVER_TOKEN`，避免代理与 VNC 被他人使用。


## 安卓桌面（KVM Android-x86）

- 服务端用 KVM 跑 Android-x86 9.0（`-m 6144M`，6GB 运存，配 4GB swap 防 OOM），data 落在 `fruver_data`/独立 qcow2 持久化；桌面完整、可装 APK。
- 画面经 QEMU VNC(127.0.0.1:5901) → websockify(6081) → nginx `/android-ws`（token 鉴权）→ App 内置原生 RFB 客户端直连，**不走 noVNC 网页**。
- 首次进入需等 Android 开机与初始化向导（约 1-2 分钟）。已内置 SuperSU/root，`su` 可获取 `uid=0`。
- 相关接口：`/api/android/status`、`/api/android/start`（会等待 VNC 就绪，最长 75 秒）。
- 服务：`fruver-android`（systemd），`fruver-update.sh` 会自动安装 qemu/adb 并加入该服务。


## 独立「安卓桌面」App（fruver desktop）

- 仓库 `desktop/` 子目录为独立 Flutter 工程：只保留远程安卓桌面（原生 RFB 客户端直连），不再内嵌于浏览器 App。
- 速度优化：优先 Hextile 编码（实测整屏 ~100KB，较 Raw 3MB 压缩约 30 倍），修复 ServerInit 名称长度重复读取导致的「卡在连接」。
- 编译：推送 `desktop-v*` tag 或手动触发 `Build fruver Desktop IPA` 工作流，产物为未签名 `fruver-desktop.ipa`。
