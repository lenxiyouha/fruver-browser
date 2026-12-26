//! Side Loader 服务端（Rust）
//! - 反代自建 Rust Anisette 服务器（anisette-server-rs，127.0.0.1:6969）
//! - 提供 AltStore / SideStore 兼容的 LiveContainer 软件源 source.json
//! - 一键从 GitHub 拉取 / 更新官方 LiveContainer IPA
//! - 统一 token 鉴权（可选）
//! - 本地回环模式（SIDEFRUVER_LOCAL=1 / --local 绑定 127.0.0.1）
//! - 配置文件上传（/admin 网页 + /api/config 接口），可自定义 servers.json / 源信息 / LiveContainer 地址
use axum::{
    body::{to_bytes, Body, Bytes},
    extract::{
        ws::{Message as WsMessage, WebSocketUpgrade},
        State,
    },
    http::{header, HeaderMap, HeaderValue, Method, StatusCode, Uri},
    response::{IntoResponse, Response},
    routing::{any, get, post},
    Json, Router,
};
use futures_util::{SinkExt, StreamExt};
use tokio_tungstenite::{connect_async, tungstenite::Message as TungMessage};
use serde::{Deserialize, Serialize};
use serde_json::json;
use std::{collections::HashMap, env, fs, path::PathBuf, sync::Arc, time::Duration};
use tokio::sync::RwLock;

const VERSION: &str = "1.2.0";
const DEFAULT_PORT: u16 = 8898;
const ANISETTE_UPSTREAM: &str = "http://127.0.0.1:6969";
const LIVE_DIR: &str = "/opt/sidefruver/live";
const LIVE_IPA: &str = "/opt/sidefruver/live/LiveContainer.ipa";
const SELF_IPA: &str = "/opt/sidefruver/live/SideFruver.ipa";
const SELF_VERSION: &str = "1.1.1";
const SELF_BUNDLE_ID: &str = "com.SideStore.SideStore";
// 默认拉取内置 SideStore 的合包（自带 7 天续签引擎），可用 SIDEFRUVER_LC_URL 覆盖
const LIVE_SOURCE_URL: &str = "https://github.com/lenxiyouha/fruver-browser/releases/download/sidefruver-lc-v1.1.1/LiveContainer%2BSideFruver.ipa";
const CONFIG_DIR: &str = "/opt/sidefruver/config";
const CONFIG_FILE: &str = "/opt/sidefruver/config/config.json";

/// 用户上传的配置文件（全部字段可选，按需覆盖服务端默认行为）
#[derive(Clone, Default, Serialize, Deserialize)]
struct UserConfig {
    /// 软件源显示名称
    #[serde(default, skip_serializing_if = "Option::is_none")]
    name: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    subtitle: Option<String>,
    /// 对外访问地址（用于生成 servers.json / source.json 里的绝对地址）
    #[serde(default, skip_serializing_if = "Option::is_none")]
    public_base: Option<String>,
    /// 自定义 Anisette 服务器列表（等价于 servers.json 的 servers 字段）
    #[serde(default, skip_serializing_if = "Option::is_none")]
    servers: Option<Vec<ServerEntry>>,
    /// 自定义 LiveContainer 拉取地址与版本号
    #[serde(default, skip_serializing_if = "Option::is_none")]
    livecontainer_url: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    livecontainer_version: Option<String>,
    /// 追加到 source.json 的自定义 App 条目
    #[serde(default, skip_serializing_if = "Option::is_none")]
    extra_apps: Option<Vec<serde_json::Value>>,
    /// 备注信息（自由填写，仅原样保存展示）
    #[serde(default, skip_serializing_if = "Option::is_none")]
    note: Option<String>,
}

#[derive(Clone, Serialize, Deserialize)]
struct ServerEntry {
    name: String,
    address: String,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    kind: Option<u32>,
}

#[derive(Clone)]
struct AppState {
    token: String,
    backend: String,
    /// 命令行/环境变量给出的默认对外地址
    public_base: String,
    bind_host: String,
    local_mode: bool,
    meta: Arc<RwLock<LiveMeta>>,
    http: reqwest::Client,
    config: Arc<RwLock<Option<UserConfig>>>,
}

#[derive(Clone, Serialize, Deserialize)]
struct LiveMeta {
    available: bool,
    version: String,
    size: u64,
    updated_at: String,
}

impl Default for LiveMeta {
    fn default() -> Self {
        Self {
            available: false,
            version: String::new(),
            size: 0,
            updated_at: String::new(),
        }
    }
}

#[tokio::main]
async fn main() {
    let port: u16 = env::var("SIDEFRUVER_PORT")
        .ok()
        .and_then(|v| v.parse().ok())
        .unwrap_or(DEFAULT_PORT);
    let token = env::var("SIDEFRUVER_TOKEN").unwrap_or_else(|_| "lll".into());
    let backend = env::var("SIDEFRUVER_BACKEND").unwrap_or_else(|_| "windows".into());
    let local_mode = env::var("SIDEFRUVER_LOCAL")
        .map(|v| matches!(v.as_str(), "1" | "true" | "TRUE" | "yes" | "on"))
        .unwrap_or(false)
        || env::args().any(|a| a == "--local" || a == "-l");
    // 本地回环模式默认只监听 127.0.0.1；普通模式默认 0.0.0.0，均可被 SIDEFRUVER_HOST 覆盖
    let default_host = if local_mode { "127.0.0.1" } else { "0.0.0.0" };
    let bind_host = env::var("SIDEFRUVER_HOST").unwrap_or_else(|_| default_host.into());
    let default_public = if local_mode {
        format!("http://127.0.0.1:{port}")
    } else {
        format!("http://85.137.246.102:{port}")
    };
    let public_base = env::var("SIDEFRUVER_PUBLIC_BASE").unwrap_or(default_public);

    fs::create_dir_all(LIVE_DIR).ok();
    fs::create_dir_all(CONFIG_DIR).ok();
    let meta = load_meta().await;
    let config = load_user_config().await;

    let state = AppState {
        token,
        backend,
        public_base: public_base.clone(),
        bind_host: bind_host.clone(),
        local_mode,
        meta: Arc::new(RwLock::new(meta)),
        http: reqwest::Client::builder()
            .timeout(Duration::from_secs(180))
            .build()
            .unwrap(),
        config: Arc::new(RwLock::new(config)),
    };

    // 若本地没有 IPA，启动时后台自动拉取
    if !PathBuf::from(LIVE_IPA).exists() {
        let s = state.clone();
        tokio::spawn(async move {
            let _ = pull_livecontainer(&s).await;
        });
    }

    let app = Router::new()
        // ---------- 根路径（兼容旧客户端，保持不动） ----------
        .route("/", get(index_page))
        .route("/health", get(health))
        .route("/servers.json", get(servers_json))
        .route("/source.json", get(source_json))
        .route("/default-sources", get(default_sources_json))
        .route("/live/LiveContainer.ipa", get(download_live))
        .route("/live/SideFruver.ipa", get(download_self))
        .route("/admin", get(admin_page))
        .route("/config", get(admin_page))
        .route("/api/livecontainer/refresh", post(refresh_live))
        .route(
            "/api/config",
            get(api_config_get).post(api_config_upload).delete(api_config_reset),
        )
        .route("/api/config/upload", post(api_config_upload))
        // Anisette：直接 /v3/*（isideload 等标准客户端只认根路径）、/anisette/*（旧配置）
        .route("/anisette", any(anisette_any))
        .route("/anisette/*path", any(anisette_any))
        .route("/v3/*path", any(anisette_any))
        // ---------- /api 前缀（indexd.top/api，同时兼容反向代理保留或剥离前缀） ----------
        .route("/api", get(index_page))
        .route("/api/health", get(health))
        .route("/api/servers.json", get(servers_json))
        .route("/api/source.json", get(source_json))
        .route("/api/default-sources", get(default_sources_json))
        .route("/api/live/LiveContainer.ipa", get(download_live))
        .route("/api/live/SideFruver.ipa", get(download_self))
        .route("/api/admin", get(admin_page))
        .route("/api/anisette", any(anisette_any))
        .route("/api/anisette/*path", any(anisette_any))
        .route("/api/v3/*path", any(anisette_any))
        .with_state(state);

    let addr = format!("{bind_host}:{port}");
    println!(
        "Side Loader server v{VERSION} listening on {addr} (local_mode={local_mode}, public_base={public_base})"
    );
    let listener = tokio::net::TcpListener::bind(&addr).await.unwrap();
    axum::serve(listener, app).await.unwrap();
}

/// 统一 token 校验（query 参数 token 或 X-SideFruver-Token 头）
fn auth_ok(state: &AppState, uri: &Uri, headers: &HeaderMap) -> bool {
    if state.token.is_empty() {
        return true;
    }
    let query = uri.query().unwrap_or("");
    let in_query = query.split('&').any(|kv| kv == format!("token={}", state.token));
    let in_header = headers
        .get("x-sidefruver-token")
        .and_then(|v| v.to_str().ok())
        .map(|v| v == state.token)
        .unwrap_or(false);
    in_query || in_header
}

fn unauthorized() -> Response {
    (StatusCode::FORBIDDEN, "invalid token").into_response()
}

/// SideStore 内置 Anisette 服务器列表源（替代 servers.sidestore.io，防止远程同步覆盖自建服务器）
/// 若用户上传了自定义配置且包含 servers 字段，则优先使用上传内容
async fn servers_json(State(state): State<AppState>, uri: Uri, headers: HeaderMap) -> Response {
    if !auth_ok(&state, &uri, &headers) {
        return unauthorized();
    }
    let cfg = state.config.read().await.clone();
    let servers = resolve_servers(&state, &cfg, &headers, &uri);
    let body = json!({ "servers": servers });
    (
        StatusCode::OK,
        [
            (header::CONTENT_TYPE, HeaderValue::from_static("application/json")),
            (header::CACHE_CONTROL, HeaderValue::from_static("no-store")),
        ],
        body.to_string(),
    )
        .into_response()
}

fn effective_base(state: &AppState, cfg: &Option<UserConfig>) -> String {
    cfg.as_ref()
        .and_then(|c| c.public_base.clone())
        .filter(|s| !s.trim().is_empty())
        .unwrap_or_else(|| state.public_base.clone())
        .trim_end_matches('/')
        .to_string()
}

/// 由请求推导对外访问地址（域名 + 可能的 /api 前缀）
/// 优先级：上传配置里的 public_base > 请求 Host/X-Forwarded-* > 启动参数默认地址
fn request_origin(headers: &HeaderMap, uri: &Uri) -> Option<String> {
    let host = headers
        .get("x-forwarded-host")
        .or_else(|| headers.get(header::HOST))
        .and_then(|v| v.to_str().ok())
        .and_then(|s| s.split(',').next())
        .map(|s| s.trim().to_string())
        .filter(|s| !s.is_empty())?;

    let proto = headers
        .get("x-forwarded-proto")
        .and_then(|v| v.to_str().ok())
        .and_then(|s| s.split(',').next())
        .map(|s| s.trim().to_lowercase())
        .filter(|s| s == "http" || s == "https")
        .unwrap_or_else(|| "http".into());

    let mut prefix = headers
        .get("x-forwarded-prefix")
        .and_then(|v| v.to_str().ok())
        .and_then(|s| s.split(',').next())
        .map(|s| s.trim().to_string())
        .filter(|s| {
            s.starts_with('/')
                && s.len() <= 64
                && !s.contains("//")
                && !s.contains('?')
                && !s.contains('#')
                && !s.contains(' ')
        })
        .unwrap_or_default();
    if prefix == "/" {
        prefix.clear();
    }
    while prefix.ends_with('/') {
        prefix.pop();
    }
    if prefix.is_empty() {
        let p = uri.path();
        if p == "/api" || p.starts_with("/api/") {
            prefix = "/api".into();
        }
    }
    Some(format!("{proto}://{host}{prefix}"))
}

fn effective_base_req(
    state: &AppState,
    cfg: &Option<UserConfig>,
    headers: &HeaderMap,
    uri: &Uri,
) -> String {
    if let Some(pb) = cfg
        .as_ref()
        .and_then(|c| c.public_base.clone())
        .filter(|s| !s.trim().is_empty())
    {
        return pb.trim_end_matches('/').to_string();
    }
    request_origin(headers, uri)
        .unwrap_or_else(|| state.public_base.clone())
        .trim_end_matches('/')
        .to_string()
}

fn resolve_servers(
    state: &AppState,
    cfg: &Option<UserConfig>,
    headers: &HeaderMap,
    uri: &Uri,
) -> Vec<ServerEntry> {
    if let Some(list) = cfg.as_ref().and_then(|c| c.servers.clone()) {
        if !list.is_empty() {
            let base = effective_base_req(state, cfg, headers, uri);
            return list
                .into_iter()
                .map(|mut s| {
                    if s.address.starts_with('/') {
                        s.address = format!("{base}{}", s.address);
                    }
                    if s.kind.is_none() {
                        s.kind = Some(2);
                    }
                    s
                })
                .collect();
        }
    }
    let base = effective_base_req(state, cfg, headers, uri);
    vec![ServerEntry {
        name: "Side Loader 自建 Anisette".into(),
        address: format!("{base}/anisette"),
        kind: Some(2),
    }]
}

async fn index_page() -> Response {
    Json(json!({
        "ok": true,
        "service": "Side Loader",
        "version": VERSION,
        "source": "/api/source.json",
        "servers": "/api/servers.json",
        "health": "/api/health",
        "admin": "/api/admin",
    }))
    .into_response()
}

async fn health(State(state): State<AppState>, uri: Uri, headers: HeaderMap) -> Response {
    if !auth_ok(&state, &uri, &headers) {
        return unauthorized();
    }
    let anisette = match state
        .http
        .get(format!("{ANISETTE_UPSTREAM}/"))
        .timeout(Duration::from_secs(5))
        .send()
        .await
    {
        Ok(r) if r.status().is_success() => "online",
        _ => "offline",
    };
    let meta = state.meta.read().await.clone();
    let cfg = state.config.read().await.clone();
    let self_size = tokio::fs::metadata(SELF_IPA).await.map(|m| m.len()).unwrap_or(0);
    Json(json!({
        "ok": true,
        "service": "sidefruver",
        "version": VERSION,
        "anisette": anisette,
        "backend": state.backend,
        "mode": if state.local_mode { "local" } else { "public" },
        "bind": format!("{}:{}", state.bind_host, env::var("SIDEFRUVER_PORT").ok().and_then(|v| v.parse::<u16>().ok()).unwrap_or(DEFAULT_PORT)),
        "publicBase": effective_base_req(&state, &cfg, &headers, &uri),
        "config": {
            "uploaded": cfg.is_some(),
            "file": config_path(),
            "note": cfg.as_ref().and_then(|c| c.note.clone()),
        },
        "livecontainer": meta,
        "sidefruver": {
            "available": self_size > 0,
            "version": SELF_VERSION,
            "bundleIdentifier": SELF_BUNDLE_ID,
            "size": self_size,
        },
    }))
    .into_response()
}

async fn source_json(State(state): State<AppState>, uri: Uri, headers: HeaderMap) -> Response {
    if !auth_ok(&state, &uri, &headers) {
        return unauthorized();
    }
    let meta = state.meta.read().await.clone();
    let cfg = state.config.read().await.clone();
    let base = effective_base_req(&state, &cfg, &headers, &uri);
    let self_size = tokio::fs::metadata(SELF_IPA).await.map(|m| m.len()).unwrap_or(0);
    let mut apps = vec![json!({
        "name": "Side Loader",
        "bundleIdentifier": SELF_BUNDLE_ID,
        "developerName": "Side Loader",
        "version": SELF_VERSION,
        "versionDate": meta.updated_at,
        "downloadURL": format!("{base}/live/SideFruver.ipa?token={}", state.token),
        "localizedDescription": "Side Loader：基于原生源码重构的中文侧载管理端，内置自建 Anisette 服务器、7 天续签本软件、外观与背景主题定制，并可一键把签名证书导入 LiveContainer。",
        "tintColor": "#6750A4",
        "category": "utilities",
        "size": self_size,
    })];
    if meta.available {
        apps.push(json!({
            "name": "LiveContainer + Side Loader",
            "bundleIdentifier": "com.kdt.livecontainer",
            "developerName": "Side Loader",
            "version": if let Some(v) = cfg.as_ref().and_then(|c| c.livecontainer_version.clone()) {
                v
            } else if meta.version.is_empty() { "3.8.0".to_string() } else { meta.version.clone() },
            "versionDate": meta.updated_at,
            "downloadURL": format!("{base}/live/LiveContainer.ipa?token={}", state.token),
            "localizedDescription": "Side Loader 合体版：内嵌原生 Side Loader 续签引擎与自建 Anisette，中文界面 + 主题外观与背景定制 + 紫色定制图标，支持一键从 Side Loader 导入证书，容器内可无限安装 iOS App。",
            "tintColor": "#6750A4",
            "category": "utilities",
            "size": meta.size,
        }));
    }
    if let Some(extra) = cfg.as_ref().and_then(|c| c.extra_apps.clone()) {
        apps.extend(extra);
    }
    let source_name = cfg
        .as_ref()
        .and_then(|c| c.name.clone())
        .filter(|s| !s.trim().is_empty())
        .unwrap_or_else(|| "Side Loader Source".into());
    let subtitle = cfg
        .as_ref()
        .and_then(|c| c.subtitle.clone())
        .filter(|s| !s.trim().is_empty())
        .unwrap_or_else(|| "自建 Anisette + 一键续签 Side Loader + LiveContainer".into());
    let body = json!({
        "name": source_name,
        "identifier": "com.fruver.sidefruver.source",
        "website": "https://github.com/LiveContainer/LiveContainer",
        "subtitle": subtitle,
        "apps": apps,
    });
    (
        StatusCode::OK,
        [(header::CONTENT_TYPE, HeaderValue::from_static("application/json"))],
        body.to_string(),
    )
        .into_response()
}

/// SideStore 默认源列表（替代 sidestore.io/default-sources），让内置浏览器自动推荐 Side Loader 源
async fn default_sources_json(State(state): State<AppState>, uri: Uri, headers: HeaderMap) -> Response {
    if !auth_ok(&state, &uri, &headers) {
        return unauthorized();
    }
    let cfg = state.config.read().await.clone();
    let base = effective_base_req(&state, &cfg, &headers, &uri);
    let token_query = if state.token.is_empty() {
        String::new()
    } else {
        format!("?token={}", state.token)
    };
    let body = json!({
        "version": 1,
        "default": [{
            "identifier": "com.fruver.sidefruver.source",
            "sourceURL": format!("{base}/source.json{token_query}"),
            "bundleIDs": ["com.SideStore.SideStore", "com.kdt.livecontainer"]
        }],
        "blocked": []
    });
    (
        StatusCode::OK,
        [
            (header::CONTENT_TYPE, HeaderValue::from_static("application/json")),
            (header::CACHE_CONTROL, HeaderValue::from_static("no-store")),
        ],
        body.to_string(),
    )
        .into_response()
}

async fn download_live(State(state): State<AppState>, uri: Uri, headers: HeaderMap) -> Response {
    if !auth_ok(&state, &uri, &headers) {
        return unauthorized();
    }
    serve_ipa(LIVE_IPA, "LiveContainer.ipa").await
}

async fn download_self(State(state): State<AppState>, uri: Uri, headers: HeaderMap) -> Response {
    if !auth_ok(&state, &uri, &headers) {
        return unauthorized();
    }
    serve_ipa(SELF_IPA, "SideFruver.ipa").await
}

async fn serve_ipa(path: &str, filename: &str) -> Response {
    match tokio::fs::read(path).await {
        Ok(bytes) => {
            let disp = format!("attachment; filename=\"{filename}\"");
            let disp = HeaderValue::from_str(&disp).unwrap_or(HeaderValue::from_static("attachment"));
            (
                StatusCode::OK,
                [
                    (header::CONTENT_TYPE, HeaderValue::from_static("application/octet-stream")),
                    (header::CONTENT_DISPOSITION, disp),
                ],
                Bytes::from(bytes),
            )
                .into_response()
        }
        Err(_) => (StatusCode::NOT_FOUND, format!("{filename} 尚未就绪")).into_response(),
    }
}

async fn refresh_live(State(state): State<AppState>, uri: Uri, headers: HeaderMap) -> Response {
    if !auth_ok(&state, &uri, &headers) {
        return unauthorized();
    }
    match pull_livecontainer(&state).await {
        Ok(meta) => Json(json!({"ok": true, "livecontainer": meta})).into_response(),
        Err(e) => (StatusCode::BAD_GATEWAY, Json(json!({"ok": false, "error": e}))).into_response(),
    }
}

async fn pull_livecontainer(state: &AppState) -> Result<LiveMeta, String> {
    let tmp = "/opt/sidefruver/live/LiveContainer.ipa.tmp";
    let cfg = state.config.read().await.clone();
    let url = env::var("SIDEFRUVER_LC_URL")
        .ok()
        .filter(|s| !s.trim().is_empty())
        .or_else(|| cfg.as_ref().and_then(|c| c.livecontainer_url.clone()).filter(|s| !s.trim().is_empty()))
        .unwrap_or_else(|| LIVE_SOURCE_URL.into());
    let resp = state
        .http
        .get(&url)
        .send()
        .await
        .map_err(|e| format!("download start: {e}"))?;
    if !resp.status().is_success() {
        return Err(format!("upstream status {}", resp.status()));
    }
    let mut file = tokio::fs::File::create(tmp)
        .await
        .map_err(|e| format!("create file: {e}"))?;
    let mut stream = resp.bytes_stream();
    let mut size = 0u64;
    while let Some(chunk) = stream.next().await {
        let chunk = chunk.map_err(|e| format!("download chunk: {e}"))?;
        size += chunk.len() as u64;
        use tokio::io::AsyncWriteExt;
        file.write_all(&chunk).await.map_err(|e| format!("write: {e}"))?;
    }
    use tokio::io::AsyncWriteExt;
    file.flush().await.ok();
    drop(file);
    tokio::fs::rename(tmp, LIVE_IPA)
        .await
        .map_err(|e| format!("rename: {e}"))?;

    let version = env::var("SIDEFRUVER_LC_VERSION")
        .ok()
        .filter(|s| !s.trim().is_empty())
        .or_else(|| cfg.as_ref().and_then(|c| c.livecontainer_version.clone()).filter(|s| !s.trim().is_empty()))
        .unwrap_or_else(|| "nightly".into());
    let meta = LiveMeta {
        available: true,
        version,
        size,
        updated_at: chrono_now(),
    };
    *state.meta.write().await = meta.clone();
    save_meta(&meta).await;
    Ok(meta)
}

fn chrono_now() -> String {
    // 无额外依赖，输出 ISO 日期
    let secs = std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)
        .map(|d| d.as_secs())
        .unwrap_or(0);
    // 简单闰年换算到 YYYY-MM-DD
    let days = secs / 86400;
    let mut y = 1970i64;
    let mut rem = days;
    loop {
        let leap = (y % 4 == 0 && y % 100 != 0) || y % 400 == 0;
        let dy = if leap { 366 } else { 365 };
        if rem < dy { break; }
        rem -= dy;
        y += 1;
    }
    let mdays = [31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31];
    let mut m = 0usize;
    while m < 12 {
        let dm = mdays[m] + if m == 1 && ((y % 4 == 0 && y % 100 != 0) || y % 400 == 0) { 1 } else { 0 };
        if rem < dm { break; }
        rem -= dm;
        m += 1;
    }
    format!("{}-{:02}-{:02}", y, m + 1, rem + 1)
}

async fn load_meta() -> LiveMeta {
    let p = PathBuf::from("/opt/sidefruver/live/meta.json");
    if let Ok(s) = tokio::fs::read_to_string(p).await {
        if let Ok(m) = serde_json::from_str(&s) {
            return m;
        }
    }
    let available = PathBuf::from(LIVE_IPA).exists();
    LiveMeta { available, ..Default::default() }
}

async fn save_meta(meta: &LiveMeta) {
    if let Ok(s) = serde_json::to_string_pretty(meta) {
        tokio::fs::write("/opt/sidefruver/live/meta.json", s).await.ok();
    }
}

/// 透传 Anisette 请求到本机 Rust anisette-server-rs
/// 注意：SideStore / AltStore 等标准 V3 客户端使用无 query 的 base URL，无法携带自定义 token，
/// 且 anisette 头不含 Apple ID 凭据，因此本组路由不强制 token 校验。
/// 把各种前置形式的 Anisette 路径归一化为上游 anisette-server 的路径：
/// /v3/get_headers、/api/v3/get_headers、/anisette/v3/get_headers、/api/anisette/v3/get_headers
/// 都映射到 /v3/get_headers
fn anisette_upstream_path(raw: &str) -> String {
    let mut p = raw.to_string();
    if p == "/api" {
        p = "/".into();
    } else if p.starts_with("/api/") {
        p = p[4..].to_string();
    }
    if p == "/anisette" || p == "/anisette/" {
        p = "/".into();
    } else if let Some(rest) = p.strip_prefix("/anisette/") {
        p = format!("/{rest}");
    }
    if p.is_empty() || !p.starts_with('/') {
        p = "/".into();
    }
    p
}

/// Anisette 统一入口：普通 HTTP 走反向代理，/v3/provisioning_session 且带 Upgrade 时走 WebSocket 转发
async fn anisette_any(
    State(state): State<AppState>,
    ws: Option<WebSocketUpgrade>,
    method: Method,
    uri: Uri,
    headers: HeaderMap,
    body: Body,
) -> Response {
    if anisette_upstream_path(uri.path()) == "/v3/provisioning_session" {
        if let Some(ws) = ws {
            return anisette_ws(State(state), ws, uri).await;
        }
    }
    anisette_proxy(State(state), method, uri, headers, body).await
}

async fn anisette_proxy(
    State(state): State<AppState>,
    method: Method,
    uri: Uri,
    headers: HeaderMap,
    body: Body,
) -> Response {
    let mut qp: HashMap<String, String> = HashMap::new();
    for part in uri.query().unwrap_or("").split('&').filter(|s| !s.is_empty()) {
        if let Some((k, v)) = part.split_once('=') {
            if k != "token" { qp.insert(k.to_string(), v.to_string()); }
        }
    }
    qp.entry("backend".into()).or_insert_with(|| state.backend.clone());
    let up_path = anisette_upstream_path(uri.path());
    let target = format!("{ANISETTE_UPSTREAM}{up_path}?{}",
        qp.iter().map(|(k, v)| format!("{k}={v}")).collect::<Vec<_>>().join("&"));

    let mut req = state.http.request(method, &target);
    for (k, v) in headers.iter() {
        if matches!(k.as_str(), "host" | "content-length" | "connection" | "token" | "x-sidefruver-token") {
            continue;
        }
        req = req.header(k, v);
    }
    match to_bytes(body, 4 * 1024 * 1024).await {
        Ok(b) => req = req.body(b),
        Err(_) => return (StatusCode::BAD_REQUEST, "body too large").into_response(),
    }
    match req.send().await {
        Ok(resp) => {
            let status = resp.status();
            let mut out = Response::builder().status(status.as_u16());
            for (k, v) in resp.headers() {
                if matches!(k.as_str(), "transfer-encoding" | "connection" | "content-length") { continue; }
                out = out.header(k, v);
            }
            match resp.bytes().await {
                Ok(bytes) => out.body(Body::from(bytes)).unwrap(),
                Err(e) => (StatusCode::BAD_GATEWAY, e.to_string()).into_response(),
            }
        }
        Err(e) => (StatusCode::BAD_GATEWAY, format!("anisette unreachable: {e}")).into_response(),
    }
}

/// V3 provisioning_session 是 WebSocket，需要双向帧转发（SideStore 首次配置设备身份时使用）
async fn anisette_ws(
    State(state): State<AppState>,
    ws: WebSocketUpgrade,
    uri: Uri,
) -> Response {
    let mut qp: HashMap<String, String> = HashMap::new();
    for part in uri.query().unwrap_or("").split('&').filter(|s| !s.is_empty()) {
        if let Some((k, v)) = part.split_once('=') {
            if k != "token" { qp.insert(k.to_string(), v.to_string()); }
        }
    }
    qp.entry("backend".into()).or_insert_with(|| state.backend.clone());
    let query = qp.iter().map(|(k, v)| format!("{k}={v}")).collect::<Vec<_>>().join("&");
    let upstream = format!("ws://127.0.0.1:6969/v3/provisioning_session?{query}");
    ws.on_upgrade(move |client| async move {
        let (mut upstream_ws, _) = match connect_async(&upstream).await {
            Ok(pair) => pair,
            Err(e) => {
                eprintln!("anisette ws upstream connect failed: {e}");
                return;
            }
        };
        let (mut client_tx, mut client_rx) = client.split();
        loop {
            tokio::select! {
                msg = client_rx.next() => {
                    match msg {
                        Some(Ok(WsMessage::Text(t))) => {
                            if upstream_ws.send(TungMessage::Text(t.into())).await.is_err() { break; }
                        }
                        Some(Ok(WsMessage::Binary(b))) => {
                            if upstream_ws.send(TungMessage::Binary(b.into())).await.is_err() { break; }
                        }
                        Some(Ok(WsMessage::Ping(b))) => {
                            if upstream_ws.send(TungMessage::Ping(b.into())).await.is_err() { break; }
                        }
                        Some(Ok(WsMessage::Pong(b))) => {
                            if upstream_ws.send(TungMessage::Pong(b.into())).await.is_err() { break; }
                        }
                        Some(Ok(WsMessage::Close(_))) | None => { break; }
                        Some(Err(_)) => break,
                        _ => {}
                    }
                }
                msg = upstream_ws.next() => {
                    match msg {
                        Some(Ok(TungMessage::Text(t))) => {
                            if client_tx.send(WsMessage::Text(t.to_string())).await.is_err() { break; }
                        }
                        Some(Ok(TungMessage::Binary(b))) => {
                            if client_tx.send(WsMessage::Binary(b.to_vec())).await.is_err() { break; }
                        }
                        Some(Ok(TungMessage::Ping(b))) => {
                            if client_tx.send(WsMessage::Ping(b.to_vec())).await.is_err() { break; }
                        }
                        Some(Ok(TungMessage::Pong(b))) => {
                            if client_tx.send(WsMessage::Pong(b.to_vec())).await.is_err() { break; }
                        }
                        Some(Ok(TungMessage::Close(_))) | None => { break; }
                        Some(Err(_)) => break,
                        _ => {}
                    }
                }
            }
        }
    })
}

// ============================================================================
// 配置文件上传 / 本地回环管理
// ============================================================================

fn config_path() -> String {
    env::var("SIDEFRUVER_CONFIG_FILE")
        .ok()
        .filter(|s| !s.trim().is_empty())
        .unwrap_or_else(|| CONFIG_FILE.to_string())
}

async fn load_user_config() -> Option<UserConfig> {
    let p = config_path();
    let s = tokio::fs::read_to_string(&p).await.ok()?;
    serde_json::from_str::<UserConfig>(&s).ok()
}

async fn save_user_config(cfg: &UserConfig) -> Result<(), String> {
    let p = config_path();
    if let Some(parent) = PathBuf::from(&p).parent() {
        tokio::fs::create_dir_all(parent)
            .await
            .map_err(|e| format!("创建配置目录失败: {e}"))?;
    }
    let body = serde_json::to_string_pretty(cfg).map_err(|e| e.to_string())?;
    let tmp = format!("{p}.tmp");
    tokio::fs::write(&tmp, body)
        .await
        .map_err(|e| format!("写入失败: {e}"))?;
    tokio::fs::rename(&tmp, &p)
        .await
        .map_err(|e| format!("保存失败: {e}"))?;
    Ok(())
}

/// 上传/覆盖配置文件。请求体为 JSON，字段全部可选，示例：
/// {"servers":[{"name":"我的 Anisette","address":"http://127.0.0.1:8898/anisette"}],
///  "name":"我的软件源","subtitle":"...","public_base":"http://127.0.0.1:8898",
///  "livecontainer_url":"https://.../LiveContainer.ipa","livecontainer_version":"3.8.16",
///  "extra_apps":[...],"note":"备注"}
async fn api_config_upload(
    State(state): State<AppState>,
    uri: Uri,
    headers: HeaderMap,
    body: Body,
) -> Response {
    if !auth_ok(&state, &uri, &headers) {
        return unauthorized();
    }
    let bytes = match to_bytes(body, 1024 * 1024).await {
        Ok(b) => b,
        Err(_) => return (StatusCode::PAYLOAD_TOO_LARGE, "配置文件不能超过 1MB").into_response(),
    };
    let text = match std::str::from_utf8(&bytes) {
        Ok(t) => t.trim(),
        Err(_) => return (StatusCode::BAD_REQUEST, "配置文件必须是 UTF-8 文本").into_response(),
    };
    if text.is_empty() {
        return (StatusCode::BAD_REQUEST, "配置文件内容为空").into_response();
    }
    let value: serde_json::Value = match serde_json::from_str(text) {
        Ok(v) => v,
        Err(e) => {
            return (StatusCode::BAD_REQUEST, Json(json!({"ok": false, "error": format!("JSON 解析失败: {e}")}))).into_response();
        }
    };
    if !value.is_object() {
        return (StatusCode::BAD_REQUEST, Json(json!({"ok": false, "error": "配置文件顶层必须是 JSON 对象"}))).into_response();
    }
    let cfg: UserConfig = match serde_json::from_value(value) {
        Ok(c) => c,
        Err(e) => {
            return (StatusCode::BAD_REQUEST, Json(json!({"ok": false, "error": format!("字段格式错误: {e}")}))).into_response();
        }
    };
    if let Err(e) = save_user_config(&cfg).await {
        return (StatusCode::INTERNAL_SERVER_ERROR, Json(json!({"ok": false, "error": e}))).into_response();
    }
    *state.config.write().await = Some(cfg.clone());
    Json(json!({
        "ok": true,
        "message": "配置已上传并立即生效",
        "uploaded": true,
        "config": cfg,
    }))
    .into_response()
}

async fn api_config_get(State(state): State<AppState>, uri: Uri, headers: HeaderMap) -> Response {
    if !auth_ok(&state, &uri, &headers) {
        return unauthorized();
    }
    let cfg = state.config.read().await.clone();
    let base = effective_base_req(&state, &cfg, &headers, &uri);
    Json(json!({
        "ok": true,
        "uploaded": cfg.is_some(),
        "file": config_path(),
        "config": cfg,
        "effective": {
            "public_base": base,
            "servers": resolve_servers(&state, &cfg, &headers, &uri),
            "mode": if state.local_mode { "local" } else { "public" },
            "bind": state.bind_host,
        },
    }))
    .into_response()
}

async fn api_config_reset(State(state): State<AppState>, uri: Uri, headers: HeaderMap) -> Response {
    if !auth_ok(&state, &uri, &headers) {
        return unauthorized();
    }
    let p = config_path();
    let _ = tokio::fs::remove_file(p).await;
    *state.config.write().await = None;
    Json(json!({"ok": true, "message": "已恢复默认配置", "uploaded": false})).into_response()
}

/// 浏览器配置页：支持直接选择/上传 JSON 配置文件，也支持粘贴编辑
async fn admin_page(State(state): State<AppState>, uri: Uri, headers: HeaderMap) -> Response {
    if !auth_ok(&state, &uri, &headers) {
        return (
            StatusCode::FORBIDDEN,
            [(header::CONTENT_TYPE, HeaderValue::from_static("text/html; charset=utf-8"))],
            "<h3>需要 token</h3><p>请在地址后加上 <code>?token=你的token</code> 再访问。</p>",
        )
            .into_response();
    }
    (
        StatusCode::OK,
        [
            (header::CONTENT_TYPE, HeaderValue::from_static("text/html; charset=utf-8")),
            (header::CACHE_CONTROL, HeaderValue::from_static("no-store")),
        ],
        ADMIN_HTML,
    )
        .into_response()
}

const ADMIN_HTML: &str = r#"<!DOCTYPE html>
<html lang="zh-CN">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<title>Side Loader 配置中心</title>
<style>
:root{color-scheme:light dark;--bg:#f7f3fb;--card:#fff;--fg:#1d1b20;--muted:#625b71;--pri:#6750a4;--pri2:#7f67be;--bd:#d0c4dd;--ok:#2e7d32;--err:#b3261e}
@media(prefers-color-scheme:dark){:root{--bg:#141218;--card:#211f26;--fg:#e6e0e9;--muted:#cac4d0;--pri:#d0bcff;--pri2:#b69df8;--bd:#49454f}}
*{box-sizing:border-box}
body{margin:0;padding:24px 14px 48px;background:var(--bg);color:var(--fg);font-family:-apple-system,BlinkMacSystemFont,"PingFang SC","Noto Sans SC",sans-serif}
.wrap{max-width:820px;margin:0 auto}
h1{font-size:26px;margin:0 0 4px;font-weight:700}
.sub{color:var(--muted);font-size:14px;margin-bottom:18px}
.card{background:var(--card);border:1px solid var(--bd);border-radius:22px;padding:18px;margin-bottom:14px}
.row{display:flex;gap:10px;flex-wrap:wrap;align-items:center}
button{appearance:none;border:0;border-radius:999px;padding:11px 20px;font-size:15px;font-weight:600;cursor:pointer;background:var(--pri);color:#fff}
button.sec{background:transparent;color:var(--pri);border:1px solid var(--bd)}
button.danger{background:transparent;color:var(--err);border:1px solid var(--err)}
button:disabled{opacity:.5;cursor:default}
textarea{width:100%;min-height:260px;margin-top:12px;padding:14px;border-radius:16px;border:1px solid var(--bd);background:transparent;color:var(--fg);font:13px/1.55 ui-monospace,SFMono-Regular,Menlo,monospace;resize:vertical}
label.file{display:inline-block;padding:10px 18px;border-radius:999px;border:1px dashed var(--pri2);color:var(--pri);cursor:pointer;font-weight:600}
input[type=file]{display:none}
.msg{padding:11px 14px;border-radius:14px;margin-top:12px;font-size:14px;display:none;white-space:pre-wrap}
.msg.ok{display:block;background:rgba(46,125,50,.14);color:var(--ok)}
.msg.err{display:block;background:rgba(179,38,30,.13);color:var(--err)}
.hint{font-size:13px;color:var(--muted);line-height:1.7;margin-top:10px}
code{background:rgba(103,80,164,.12);padding:1px 6px;border-radius:6px}
</style>
</head>
<body>
<div class="wrap">
<h1>Side Loader 配置中心</h1>
<div class="sub">上传你自己的配置文件，立即覆盖 servers.json、软件源信息与 LiveContainer 拉取地址（支持本地回环部署）</div>

<div class="card">
  <div class="row">
    <label class="file">选择 JSON 配置文件<input type="file" id="file" accept=".json,application/json,text/plain"></label>
    <button id="btnUpload">上传并生效</button>
    <button class="sec" id="btnLoad">读取当前配置</button>
    <button class="danger" id="btnReset">恢复默认</button>
  </div>
  <textarea id="cfg" spellcheck="false" placeholder='{
  "name": "我的 Side Loader 源",
  "subtitle": "自建 Anisette + 续签",
  "public_base": "http://127.0.0.1:8898",
  "servers": [
    { "name": "本地回环 Anisette", "address": "http://127.0.0.1:8898/anisette", "kind": 2 }
  ],
  "livecontainer_url": "https://example.com/LiveContainer.ipa",
  "livecontainer_version": "3.8.16",
  "extra_apps": [],
  "note": "备注"
}'></textarea>
  <div class="hint">
    所有字段均可选：<code>servers</code> 自定义 Anisette 列表（即 servers.json）；<code>public_base</code> 对外地址（本地回环填 <code>http://127.0.0.1:8898</code>）；<code>name</code>/<code>subtitle</code> 软件源标题；<code>livecontainer_url</code>/<code>livecontainer_version</code> 自定义 LiveContainer 拉取源；<code>extra_apps</code> 追加源内 App。
  </div>
  <div id="msg" class="msg"></div>
</div>
</div>
<script>
const token = new URLSearchParams(location.search).get('token') || '';
const $ = id => document.getElementById(id);
function show(text, ok){ const m=$('msg'); m.textContent=text; m.className='msg '+(ok?'ok':'err'); }
function q(){ return token ? ('?token='+encodeURIComponent(token)) : ''; }
$('file').addEventListener('change', e=>{
  const f=e.target.files[0]; if(!f) return;
  const r=new FileReader(); r.onload=()=>{ $('cfg').value=r.result; show('已读取文件 '+f.name+'，点击「上传并生效」应用', true); }; r.readAsText(f,'utf-8');
});
$('btnUpload').onclick = async ()=>{
  const body=$('cfg').value.trim();
  if(!body){ show('请先选择或粘贴配置文件内容', false); return; }
  try{
    const res=await fetch('/api/config/upload'+q(), {method:'POST', headers:{'Content-Type':'application/json','X-SideFruver-Token':token}, body});
    const j=await res.json();
    if(res.ok && j.ok){ show('✓ '+(j.message||'上传成功'), true); } else { show('✗ '+(j.error||('HTTP '+res.status)), false); }
  }catch(e){ show('✗ 请求失败: '+e, false); }
};
$('btnLoad').onclick = async ()=>{
  try{
    const res=await fetch('/api/config'+q(), {headers:{'X-SideFruver-Token':token}});
    const j=await res.json();
    if(res.ok && j.ok){ $('cfg').value = j.config ? JSON.stringify(j.config,null,2) : JSON.stringify(j.effective,null,2); show(j.uploaded?'当前为已上传配置':'当前为默认配置', true); }
    else show('✗ '+(j.error||('HTTP '+res.status)), false);
  }catch(e){ show('✗ 请求失败: '+e, false); }
};
$('btnReset').onclick = async ()=>{
  if(!confirm('确定恢复默认配置？已上传的配置文件会被删除。')) return;
  try{
    const res=await fetch('/api/config'+q(), {method:'DELETE', headers:{'X-SideFruver-Token':token}});
    const j=await res.json();
    if(res.ok && j.ok){ show('✓ '+(j.message||'已恢复默认'), true); } else { show('✗ '+(j.error||('HTTP '+res.status)), false); }
  }catch(e){ show('✗ 请求失败: '+e, false); }
};
$('btnLoad').click();
</script>
</body>
</html>
"#;
