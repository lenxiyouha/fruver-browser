//! SideFruver 服务端（Rust）
//! - 反代自建 Rust Anisette 服务器（anisette-server-rs，127.0.0.1:6969）
//! - 提供 AltStore / SideStore 兼容的 LiveContainer 软件源 source.json
//! - 一键从 GitHub 拉取 / 更新官方 LiveContainer IPA
//! - 统一 token 鉴权（可选）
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

const VERSION: &str = "1.0.0";
const DEFAULT_PORT: u16 = 8898;
const ANISETTE_UPSTREAM: &str = "http://127.0.0.1:6969";
const LIVE_DIR: &str = "/opt/sidefruver/live";
const LIVE_IPA: &str = "/opt/sidefruver/live/LiveContainer.ipa";
const SELF_IPA: &str = "/opt/sidefruver/live/SideFruver.ipa";
const SELF_VERSION: &str = "1.2.1";
const SELF_BUNDLE_ID: &str = "com.fruver.sidefruver";
// 默认拉取内置 SideStore 的合包（自带 7 天续签引擎），可用 SIDEFRUVER_LC_URL 覆盖
const LIVE_SOURCE_URL: &str = "https://github.com/LiveContainer/LiveContainer/releases/latest/download/LiveContainer%2BSideStore.ipa";

#[derive(Clone)]
struct AppState {
    token: String,
    backend: String,
    public_base: String,
    meta: Arc<RwLock<LiveMeta>>,
    http: reqwest::Client,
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
    let public_base = env::var("SIDEFRUVER_PUBLIC_BASE")
        .unwrap_or_else(|_| format!("http://85.137.246.102:{port}"));

    fs::create_dir_all(LIVE_DIR).ok();
    let meta = load_meta().await;

    let state = AppState {
        token,
        backend,
        public_base,
        meta: Arc::new(RwLock::new(meta)),
        http: reqwest::Client::builder()
            .timeout(Duration::from_secs(180))
            .build()
            .unwrap(),
    };

    // 若本地没有 IPA，启动时后台自动拉取
    if !PathBuf::from(LIVE_IPA).exists() {
        let s = state.clone();
        tokio::spawn(async move {
            let _ = pull_livecontainer(&s).await;
        });
    }

    let app = Router::new()
        .route("/health", get(health))
        .route("/servers.json", get(servers_json))
        .route("/source.json", get(source_json))
        .route("/api/livecontainer/refresh", post(refresh_live))
        .route("/live/LiveContainer.ipa", get(download_live))
        .route("/live/SideFruver.ipa", get(download_self))
        .route("/anisette", any(anisette_proxy))
        .route("/anisette/", any(anisette_proxy))
        .route("/anisette/v3/client_info", any(anisette_proxy))
        .route("/anisette/v3/get_headers", any(anisette_proxy))
        .route("/anisette/v3/provisioning_session", any(anisette_ws))
        .with_state(state);

    let addr = format!("0.0.0.0:{port}");
    println!("SideFruver server v{VERSION} listening on {addr}");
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
async fn servers_json(State(state): State<AppState>) -> Response {
    let base = state.public_base.trim_end_matches('/');
    let body = json!({
        "servers": [{
            "name": "SideFruver 自建 Anisette",
            "address": format!("{base}/anisette"),
            "kind": 2
        }]
    });
    (StatusCode::OK, Json(body)).into_response()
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
    let self_size = tokio::fs::metadata(SELF_IPA).await.map(|m| m.len()).unwrap_or(0);
    Json(json!({
        "ok": true,
        "service": "sidefruver",
        "version": VERSION,
        "anisette": anisette,
        "backend": state.backend,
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
    let base = state.public_base.trim_end_matches('/');
    let self_size = tokio::fs::metadata(SELF_IPA).await.map(|m| m.len()).unwrap_or(0);
    let mut apps = vec![json!({
        "name": "SideFruver",
        "bundleIdentifier": SELF_BUNDLE_ID,
        "developerName": "SideFruver",
        "version": SELF_VERSION,
        "versionDate": meta.updated_at,
        "downloadURL": format!("{base}/live/SideFruver.ipa?token={}", state.token),
        "localizedDescription": "MD3 Expressive 侧载管理端：自建 Anisette、一键续签本软件、证书直导 LiveContainer。",
        "tintColor": "#6750A4",
        "category": "utilities",
        "size": self_size,
    })];
    if meta.available {
        apps.push(json!({
            "name": "LiveContainer + SideStore",
            "bundleIdentifier": "com.kdt.livecontainer",
            "developerName": "LiveContainer Team",
            "version": if meta.version.is_empty() { "3.8.0" } else { &meta.version },
            "versionDate": meta.updated_at,
            "downloadURL": format!("{base}/live/LiveContainer.ipa?token={}", state.token),
            "localizedDescription": "内置 SideStore 续签引擎，配合自建 Anisette 服务器实现免费 Apple ID 7 天自动续签；可在容器内运行多个 iOS App，无需占用额外侧载名额。",
            "tintColor": "#6750A4",
            "category": "utilities",
            "size": meta.size,
        }));
    }
    let body = json!({
        "name": "SideFruver Source",
        "identifier": "com.fruver.sidefruver.source",
        "website": "https://github.com/LiveContainer/LiveContainer",
        "subtitle": "自建 Anisette + 一键续签 SideFruver + LiveContainer",
        "apps": apps,
    });
    (
        StatusCode::OK,
        [(header::CONTENT_TYPE, HeaderValue::from_static("application/json"))],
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
    let url = env::var("SIDEFRUVER_LC_URL").unwrap_or_else(|_| LIVE_SOURCE_URL.into());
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

    let version = env::var("SIDEFRUVER_LC_VERSION").unwrap_or_else(|_| "nightly".into());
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
    let path = uri.path().trim_start_matches("/anisette");
    let path = if path.is_empty() { "/" } else { path };
    let target = format!("{ANISETTE_UPSTREAM}{path}?{}",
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
