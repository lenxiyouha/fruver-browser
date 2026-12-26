#!/usr/bin/env bash
# Side Loader 服务端一键安装脚本（Rust Anisette + LiveContainer 一键源）
# 用法：bash setup.sh [token] [backend] [公网地址] [public|local]
# 例：  bash setup.sh lll windows http://85.137.246.102:8898
#       bash setup.sh lll windows http://127.0.0.1:8898 local   # 本地回环模式，仅监听 127.0.0.1
set -euo pipefail

TOKEN="${1:-lll}"
BACKEND="${2:-windows}"
MODE="${4:-public}"
if [ "$MODE" = "local" ]; then
  HOST="127.0.0.1"
  PUBLIC_BASE="${3:-http://127.0.0.1:8898}"
else
  HOST="0.0.0.0"
  PUBLIC_BASE="${3:-http://$(curl -s -m 6 ifconfig.me || echo 127.0.0.1):8898}"
fi
PORT=8898
REPO="lenxiyouha/fruver-browser"
RELEASE_TAG="sidefruver-server-v1.2.0"

echo "==> Side Loader 一键部署"
echo "    token=$TOKEN  backend=$BACKEND  public=$PUBLIC_BASE  port=$PORT  mode=$MODE host=$HOST"

# ---------- 1. Docker（运行 Rust anisette-server-rs 官方多架构镜像） ----------
if ! command -v docker >/dev/null 2>&1; then
  echo "==> 安装 Docker…"
  curl -fsSL https://get.docker.com | sh
fi
systemctl enable --now docker >/dev/null 2>&1 || true

echo "==> 启动 Rust Anisette 服务器（anisette-server-rs, --backend $BACKEND）…"
docker rm -f sidefruver-anisette >/dev/null 2>&1 || true
docker run -d --name sidefruver-anisette --restart unless-stopped \
  -p 127.0.0.1:6969:6969 \
  --mount type=volume,src=sidefruver-anisette-data,dst=/data \
  ghcr.io/fdkevin0/anisette-server-rs:latest --backend "$BACKEND"

# ---------- 2. 安装 Rust 编写的 sidefruver-server 主服务 ----------
echo "==> 安装 sidefruver-server (Rust 二进制)…"
BIN_URL="https://github.com/$REPO/releases/download/$RELEASE_TAG/sidefruver-server"
if curl -fsSL "$BIN_URL" -o /usr/local/bin/sidefruver-server; then
  chmod +x /usr/local/bin/sidefruver-server
else
  echo "    预编译二进制不可用，尝试本机 cargo 编译…"
  if ! command -v cargo >/dev/null 2>&1; then
    curl --proto '=https' --tlsv1.2 -sSf https://sh.rustup.rs | sh -s -- -y
    # shellcheck disable=SC1091
    source "$HOME/.cargo/env"
  fi
  mkdir -p /opt/sidefruver/src
  curl -fsSL "https://github.com/$REPO/releases/download/$RELEASE_TAG/sidefruver-server-src.tar.gz" \
    -o /opt/sidefruver/src.tar.gz || true
  echo "    请将 sidefruver-server 源码放到 /opt/sidefruver/src 后执行 cargo build --release"
  exit 1
fi

# ---------- 3. systemd 服务 ----------
mkdir -p /opt/sidefruver/live /opt/sidefruver/config
cat > /etc/systemd/system/sidefruver.service << EOF
[Unit]
Description=Side Loader Rust Server (Anisette proxy + LiveContainer source)
After=network-online.target docker.service
Wants=network-online.target

[Service]
Type=simple
Environment=SIDEFRUVER_PORT=$PORT
Environment=SIDEFRUVER_HOST=$HOST
Environment=SIDEFRUVER_LOCAL=$([ "$MODE" = "local" ] && echo 1 || echo 0)
Environment=SIDEFRUVER_TOKEN=$TOKEN
Environment=SIDEFRUVER_BACKEND=$BACKEND
Environment=SIDEFRUVER_PUBLIC_BASE=$PUBLIC_BASE
Environment=SIDEFRUVER_CONFIG_FILE=/opt/sidefruver/config/config.json
ExecStart=/usr/local/bin/sidefruver-server
Restart=always
RestartSec=3

[Install]
WantedBy=multi-user.target
EOF

systemctl daemon-reload
systemctl enable --now sidefruver.service

# ---------- 4. 防火墙放行 ----------
if command -v ufw >/dev/null 2>&1; then
  ufw allow "$PORT/tcp" >/dev/null 2>&1 || true
fi

# ---------- 5. 等待并触发 LiveContainer IPA 拉取 ----------
echo "==> 等待服务就绪…"
for _ in $(seq 1 20); do
  if curl -fsS -m 2 "http://127.0.0.1:$PORT/health?token=$TOKEN" >/dev/null 2>&1; then
    break
  fi
  sleep 1
done
echo "==> 拉取 LiveContainer 合体包（可稍后重试）…"
curl -fsS -m 10 -X POST "http://127.0.0.1:$PORT/api/livecontainer/refresh?token=$TOKEN" || true

echo ""
echo "==> 完成！"
echo "    健康检查: $PUBLIC_BASE/health?token=$TOKEN"
echo "    软件源:   $PUBLIC_BASE/source.json?token=$TOKEN"
echo "    Anisette: $PUBLIC_BASE/anisette (在 SideStore 中填此地址)"
echo "    LiveContainer IPA: $PUBLIC_BASE/live/LiveContainer.ipa?token=$TOKEN"
echo "    配置上传页: $PUBLIC_BASE/admin?token=$TOKEN  (可上传自定义 JSON 配置：servers / 源信息 / LiveContainer 地址)"
