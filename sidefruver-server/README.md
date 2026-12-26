# Side Loader Server v1.2.0

Rust 编写的 Side Loader 后端：自建 Anisette 反向代理 + SideStore 兼容软件源 + LiveContainer 托管，支持**本地回环模式**与**自行上传配置文件**。

## 域名与 `/api` 路径

服务端路由同时支持三种前缀（老客户端无需任何改动）：

- 根路径：`/health`、`/source.json`、`/servers.json`、`/live/SideFruver.ipa`、`/anisette/v3/*`、`/v3/*`
- `/api` 前缀：`/api/health`、`/api/source.json`、`/api/servers.json`、`/api/live/SideFruver.ipa`、`/api/anisette/v3/*`、`/api/v3/*`
- 根路径 `/v3/get_headers`、`/v3/client_info`、`/v3/provisioning_session` 直接兼容 isideload 等只认根路径的标准 Anisette 客户端

`source.json` / `servers.json` 里的绝对地址会按请求的 `Host`（及 `X-Forwarded-Proto` / `X-Forwarded-Prefix`）自动生成：通过 `http://indexd.top/api/source.json` 访问时，返回的 IPA 下载地址与 Anisette 地址都会是 `http://indexd.top/api/...`；通过 `http://85.137.246.102:8898/source.json` 访问则沿用旧地址。若上传配置里显式写了 `public_base`，则以该值为准。

## 功能

| 路由 | 说明 |
| --- | --- |
| `GET /health?token=` | 健康检查（含模式、绑定地址、配置状态） |
| `GET /servers.json?token=` | SideStore / Side Loader 内置 Anisette 服务器列表（可被上传配置覆盖） |
| `GET /source.json?token=` | AltStore/SideStore 兼容软件源（Side Loader + LiveContainer） |
| `GET /live/LiveContainer.ipa?token=` | 下载 LiveContainer（或合体版）IPA |
| `GET /live/SideFruver.ipa?token=` | 下载 Side Loader 原生 IPA |
| `POST /api/livecontainer/refresh?token=` | 后台重新拉取 LiveContainer IPA |
| `/anisette*` | 透传到本机 `127.0.0.1:6969` 的 Rust Anisette（含 V3 WebSocket） |
| `GET /admin?token=` | **配置中心网页**：选择/粘贴 JSON 配置文件，上传即生效 |
| `GET/POST/DELETE /api/config?token=` | 配置查询 / 上传 / 恢复默认（也支持 `POST /api/config/upload`） |

## 本地回环模式

默认监听 `0.0.0.0`；开启本地回环后只监听 `127.0.0.1`，并且 `servers.json` 默认地址自动变成 `http://127.0.0.1:PORT/anisette`：

```bash
# 方式一：环境变量
SIDEFRUVER_LOCAL=1 SIDEFRUVER_PORT=8898 ./sidefruver-server

# 方式二：命令行参数
./sidefruver-server --local

# 方式三：部署脚本第 4 个参数
bash setup.sh lll windows http://127.0.0.1:8898 local
```

任意模式都可用 `SIDEFRUVER_HOST=127.0.0.1` 显式指定监听地址，用 `SIDEFRUVER_PUBLIC_BASE=http://127.0.0.1:8898` 指定对外地址。

## 上传配置文件

配置文件是一个 JSON 对象，**所有字段均可选**，上传后立即覆盖对应默认行为并持久化到 `/opt/sidefruver/config/config.json`：

```json
{
  "name": "我的 Side Loader 源",
  "subtitle": "自建 Anisette + 7 天续签",
  "public_base": "http://127.0.0.1:8898",
  "servers": [
    { "name": "本地回环 Anisette", "address": "http://127.0.0.1:8898/anisette", "kind": 2 }
  ],
  "livecontainer_url": "https://example.com/LiveContainer+SideFruver.ipa",
  "livecontainer_version": "3.8.16",
  "extra_apps": [],
  "note": "备注"
}
```

字段说明：

- `servers`：自定义 Anisette 服务器列表，等价于直接上传 `servers.json`；`address` 以 `/` 开头时自动拼上 `public_base`。
- `public_base`：生成 `servers.json` / `source.json` 中绝对地址所用的对外基址。
- `name` / `subtitle`：软件源标题与副标题。
- `livecontainer_url` / `livecontainer_version`：自定义 LiveContainer 拉取地址与展示版本号。
- `extra_apps`：追加到 `source.json` 的自定义 App 条目数组（AltStore Source 格式）。
- `note`：备注，原样保存。

### 上传方式

1. 浏览器打开 `http://<服务器>:8898/admin?token=<token>`，选择 JSON 文件 → 点击「上传并生效」；也可直接粘贴编辑，支持「读取当前配置」「恢复默认」。
2. 命令行：

```bash
curl -X POST "http://85.137.246.102:8898/api/config/upload?token=lll" \
  -H 'Content-Type: application/json' \
  --data-binary @my-config.json

# 查看当前配置 / 恢复默认
curl "http://85.137.246.102:8898/api/config?token=lll"
curl -X DELETE "http://85.137.246.102:8898/api/config?token=lll"
```

> 配置接口与 `/admin` 均受 token 保护（`?token=` 或 `X-SideFruver-Token` 头）；`/anisette*` 为兼容标准客户端不校验 token。

## 环境变量

| 变量 | 默认值 | 说明 |
| --- | --- | --- |
| `SIDEFRUVER_PORT` | `8898` | 监听端口 |
| `SIDEFRUVER_HOST` | `0.0.0.0`（本地回环模式 `127.0.0.1`） | 监听地址 |
| `SIDEFRUVER_LOCAL` | `0` | `1` 开启本地回环模式 |
| `SIDEFRUVER_TOKEN` | `lll` | 访问令牌 |
| `SIDEFRUVER_BACKEND` | `windows` | Anisette 后端 |
| `SIDEFRUVER_PUBLIC_BASE` | `http://85.137.246.102:8898` | 对外基址 |
| `SIDEFRUVER_CONFIG_FILE` | `/opt/sidefruver/config/config.json` | 上传配置保存路径 |
| `SIDEFRUVER_LC_URL` | 官方/自建 LiveContainer 地址 | 覆盖 LiveContainer 拉取地址（优先级高于上传配置） |

## 构建

```bash
cargo build --release
# 产物：target/release/sidefruver-server
```
