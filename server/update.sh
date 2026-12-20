#!/usr/bin/env bash
# fruver server 一键升级脚本（v2.1.0+5）
# 新增：VNC 模式（服务器真实浏览器 + noVNC 实时回传）、网页默认移动端布局
# 用法：在服务器上 sudo bash fruver-update.sh
set -euo pipefail

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BASE="https://raw.githubusercontent.com/lenxiyouha/fruver-browser/main/server"
VENV="$DIR/.venv"
PY="$VENV/bin/python3"
PIP="$VENV/bin/pip"
INNER_PORT=8898          # nginx 后面 Flask 的内部端口
PUBLIC_PORT=""
NGINX_BIN=""
NGINX_CONF=""
CONF_FILE=""

echo "================================================"
echo " fruver server 升级到 v2.1.0+5（VNC 模式 + 移动端布局）"
echo " 目录: $DIR"
echo "================================================"

if [ "$EUID" -ne 0 ]; then
  echo "请用 root 运行：sudo bash update.sh"
  exit 1
fi
if [ ! -x "$PY" ]; then
  echo "未发现 .venv，请先运行 setup.sh 完成初始安装"
  exit 1
fi

TS=$(date +%Y%m%d_%H%M%S)
UNIT=/etc/systemd/system/fruver.service

# ---------- 读取现有配置（token / TTL）
OLD_TOKEN=""
OLD_TTL=""
if [ -f "$UNIT" ]; then
  OLD_TOKEN=$(grep -E '^Environment=FRUVER_TOKEN=' "$UNIT" | head -1 | cut -d= -f3- || true)
  OLD_TTL=$(grep -E '^Environment=FRUVER_TTL_HOURS=' "$UNIT" | head -1 | cut -d= -f3- || true)
fi
TOKEN="${OLD_TOKEN:-}"
TTL="${OLD_TTL:-24}"

# ---------- 备份
cp "$DIR/server.py" "$DIR/server.py.bak.$TS"
[ -f "$DIR/vnc_daemon.py" ] && cp "$DIR/vnc_daemon.py" "$DIR/vnc_daemon.py.bak.$TS"
[ -f "$DIR/android_daemon.py" ] && cp "$DIR/android_daemon.py" "$DIR/android_daemon.py.bak.$TS"
[ -f "$DIR/requirements.txt" ] && cp "$DIR/requirements.txt" "$DIR/requirements.txt.bak.$TS"
[ -f "$UNIT" ] && cp "$UNIT" "$UNIT.bak.$TS"
echo "已备份旧文件（.bak.$TS）"

# ---------- 下载新文件（多源兜底）
download() {
  local file="$1" out="$2"
  for SRC in \
    "$BASE/$file" \
    "https://cdn.jsdelivr.net/gh/lenxiyouha/fruver-browser@main/server/$file"; do
    if curl -fsSL --max-time 30 "$SRC" -o "$out"; then
      echo "  $file <- $SRC"
      return 0
    fi
  done
  return 1
}

echo "下载文件 ..."
download "server.py" "$DIR/server.py.new" || { echo "❌ server.py 下载失败，已保留原文件"; exit 1; }
download "vnc_daemon.py" "$DIR/vnc_daemon.py.new" || { echo "❌ vnc_daemon.py 下载失败，已保留原文件"; rm -f "$DIR/server.py.new"; exit 1; }
download "android_daemon.py" "$DIR/android_daemon.py.new" || { echo "⚠️ android_daemon.py 下载失败，跳过安卓环境更新"; rm -f "$DIR/android_daemon.py.new"; }
download "requirements.txt" "$DIR/requirements.txt.new" || { echo "⚠️ requirements 下载失败，沿用旧文件"; rm -f "$DIR/requirements.txt.new"; }

# ---------- 语法校验后替换
for f in server.py.new vnc_daemon.py.new android_daemon.py.new; do
  [ -f "$DIR/$f" ] || continue
  if ! python3 -c "import ast,sys; ast.parse(open(sys.argv[1],encoding='utf-8').read())" "$DIR/$f" 2>/dev/null; then
    echo "❌ $f 语法校验失败，已保留原文件"
    rm -f "$DIR/server.py.new" "$DIR/vnc_daemon.py.new" "$DIR/android_daemon.py.new" "$DIR/requirements.txt.new"
    exit 1
  fi
done
mv "$DIR/server.py.new" "$DIR/server.py"
mv "$DIR/vnc_daemon.py.new" "$DIR/vnc_daemon.py"
[ -f "$DIR/android_daemon.py.new" ] && mv "$DIR/android_daemon.py.new" "$DIR/android_daemon.py"
[ -f "$DIR/requirements.txt.new" ] && mv "$DIR/requirements.txt.new" "$DIR/requirements.txt"
chmod +x "$DIR/vnc_daemon.py" "$DIR/android_daemon.py"
echo "文件已更新"

# ---------- 系统依赖（VNC / noVNC / 中文字体）
echo ">>> 检查系统依赖（xvfb x11vnc novnc websockify）..."
if command -v apt-get >/dev/null 2>&1; then
  NEED=""
  command -v Xvfb >/dev/null 2>&1 || NEED="$NEED xvfb"
  command -v x11vnc >/dev/null 2>&1 || NEED="$NEED x11vnc"
  command -v websockify >/dev/null 2>&1 || NEED="$NEED websockify"
  [ -d /usr/share/novnc ] || NEED="$NEED novnc"
  fc-list :lang=zh >/dev/null 2>&1 || NEED="$NEED fonts-wqy-zenhei"
  command -v qemu-system-x86_64 >/dev/null 2>&1 || NEED="$NEED qemu-system-x86"
  command -v adb >/dev/null 2>&1 || NEED="$NEED adb"
  if [ -n "$NEED" ]; then
    export DEBIAN_FRONTEND=noninteractive
    apt-get update -qq || true
    echo "  apt-get install$NEED"
    # shellcheck disable=SC2086
    apt-get install -y -qq $NEED >/dev/null 2>&1 || apt-get install -y $NEED || echo "⚠️ 部分系统包安装失败，VNC 模式可能不可用"
  fi
else
  command -v x11vnc >/dev/null 2>&1 || echo "⚠️ 非 apt 系统，请手动安装 Xvfb、x11vnc、noVNC(websockify)"
fi

# ---------- Python 依赖
echo ">>> 安装 Python 依赖..."
"$PIP" install -q --upgrade pip >/dev/null 2>&1 || true
"$PIP" install -q -r "$DIR/requirements.txt"

# ---------- Playwright Chromium（渲染核心 + VNC 浏览器共用）
if ! ls "$DIR"/.pw-browsers/chromium-*/chrome-linux*/chrome >/dev/null 2>&1; then
  echo ">>> 安装 Playwright Chromium（首次约 150MB，需要几分钟）..."
  PLAYWRIGHT_BROWSERS_PATH="$DIR/.pw-browsers" "$PY" -m playwright install chromium 2>&1 | tail -3 || true
fi

# ---------- nginx：同一 8899 端口分流 /vnc-ws 与 /novnc/
echo ">>> 配置 nginx 端口分流..."
if [ -d /www/server/panel/vhost/nginx ] && [ -x /www/server/nginx/sbin/nginx ]; then
  NGINX_BIN=/www/server/nginx/sbin/nginx
  NGINX_CONF=/www/server/nginx/conf/nginx.conf
  CONF_FILE=/www/server/panel/vhost/nginx/fruver.conf
elif [ -d /etc/nginx/conf.d ] && command -v nginx >/dev/null 2>&1; then
  NGINX_BIN=$(command -v nginx)
  NGINX_CONF=/etc/nginx/nginx.conf
  CONF_FILE=/etc/nginx/conf.d/fruver.conf
elif command -v apt-get >/dev/null 2>&1; then
  export DEBIAN_FRONTEND=noninteractive
  apt-get install -y -qq nginx >/dev/null 2>&1 || true
  if [ -d /etc/nginx/conf.d ] && command -v nginx >/dev/null 2>&1; then
    NGINX_BIN=$(command -v nginx)
    NGINX_CONF=/etc/nginx/nginx.conf
    CONF_FILE=/etc/nginx/conf.d/fruver.conf
  fi
fi

# 对外端口：优先沿用已有 nginx 配置里的端口，其次沿用旧 fruver.service 的端口
if [ -n "$CONF_FILE" ] && [ -f "$CONF_FILE" ]; then
  PUBLIC_PORT=$(grep -oE 'listen[[:space:]]+[0-9]+' "$CONF_FILE" | head -1 | grep -oE '[0-9]+' || true)
fi
if [ -z "$PUBLIC_PORT" ]; then
  OLD_PORT=$(grep -E '^Environment=FRUVER_PORT=' "$UNIT" 2>/dev/null | head -1 | cut -d= -f3- || true)
  if [ -n "$OLD_PORT" ] && [ "$OLD_PORT" != "$INNER_PORT" ]; then
    PUBLIC_PORT="$OLD_PORT"
  else
    PUBLIC_PORT="8899"
  fi
fi
PUBLIC_PORT="${FRUVER_PUBLIC_PORT:-$PUBLIC_PORT}"

write_nginx_conf() {
  local tmp
  tmp=$(mktemp)
  cat > "$tmp" <<'EOF'
# fruver browser 统一入口（v2.1.0）：
#   /vnc-ws -> websockify(127.0.0.1:6080)  /novnc/ -> noVNC 静态页面
#   其余请求 -> fruver Flask(127.0.0.1:8898)
server {
    listen __PORT__;
    server_name _;
    client_max_body_size 20m;

    location = /vnc-ws {
        proxy_pass http://127.0.0.1:6080;
        proxy_http_version 1.1;
        proxy_set_header Upgrade $http_upgrade;
        proxy_set_header Connection "upgrade";
        proxy_set_header Host $host;
        proxy_read_timeout 3600s;
        proxy_send_timeout 3600s;
        proxy_buffering off;
    }

    location /novnc/ {
        alias /usr/share/novnc/;
        index vnc.html;
        add_header Cache-Control "public, max-age=86400";
    }

    location / {
        proxy_pass http://127.0.0.1:8898;
        proxy_http_version 1.1;
        proxy_set_header Host $http_host;
        proxy_set_header X-Real-IP $remote_addr;
        proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto $scheme;
        proxy_set_header Range $http_range;
        proxy_set_header If-Range $http_if_range;
        proxy_read_timeout 300s;
        proxy_send_timeout 300s;
        proxy_buffering off;
        proxy_request_buffering off;
    }
}
EOF
  sed "s/__PORT__/$PUBLIC_PORT/g" "$tmp" > "$CONF_FILE"
  rm -f "$tmp"
}

NGINX_OK=0
if [ -n "$NGINX_BIN" ] && [ -n "$CONF_FILE" ]; then
  [ -f "$CONF_FILE" ] && cp "$CONF_FILE" "$CONF_FILE.bak.$TS" || true
  [ -d /usr/share/novnc ] && chmod -R a+rX /usr/share/novnc 2>/dev/null || true
  write_nginx_conf
  if "$NGINX_BIN" -t -c "$NGINX_CONF" >/tmp/fruver_nginx_test.log 2>&1; then
    NGINX_OK=1
    echo "  nginx 配置已写入：$CONF_FILE（对外端口 $PUBLIC_PORT -> 内部 $INNER_PORT）"
  else
    echo "⚠️ nginx 配置校验失败，已回退（VNC 模式暂不可用）："
    tail -5 /tmp/fruver_nginx_test.log || true
    if [ -f "$CONF_FILE.bak.$TS" ]; then mv "$CONF_FILE.bak.$TS" "$CONF_FILE"; else rm -f "$CONF_FILE"; fi
  fi
fi

# ---------- systemd: fruver.service（Flask 改监听本机内部端口）
echo ">>> 更新 systemd 服务..."
NEW_UNIT=$(mktemp)
{
  printf '%s\n' '[Unit]' 'Description=fruver browser server' 'After=network-online.target' 'Wants=network-online.target' ''
  printf '%s\n' '[Service]' 'Type=simple' "WorkingDirectory=$DIR"
  if [ "$NGINX_OK" -eq 1 ]; then
    printf '%s\n' 'Environment=FRUVER_HOST=127.0.0.1' "Environment=FRUVER_PORT=$INNER_PORT"
  else
    printf '%s\n' 'Environment=FRUVER_HOST=0.0.0.0' "Environment=FRUVER_PORT=$PUBLIC_PORT"
  fi
  printf '%s\n' "Environment=FRUVER_TOKEN=$TOKEN" "Environment=FRUVER_TTL_HOURS=$TTL" \
    "Environment=PLAYWRIGHT_BROWSERS_PATH=$DIR/.pw-browsers"
  if [ -f "$UNIT" ]; then
    grep '^Environment=' "$UNIT" | grep -vE '^Environment=(FRUVER_(HOST|PORT|TOKEN|TTL_HOURS)|PLAYWRIGHT_BROWSERS_PATH)=' || true
  fi
  printf '%s\n' "ExecStart=$PY $DIR/server.py" 'Restart=always' 'RestartSec=3' \
    'StandardOutput=journal' 'StandardError=journal' '' '[Install]' 'WantedBy=multi-user.target'
} > "$NEW_UNIT"
cp "$NEW_UNIT" "$UNIT"
rm -f "$NEW_UNIT"

# ---------- systemd: fruver-vnc.service（Xvfb + Chromium + x11vnc + websockify）
cat > /etc/systemd/system/fruver-vnc.service <<EOF
[Unit]
Description=fruver VNC browser (Chromium on Xvfb + noVNC backend)
After=network.target

[Service]
Type=simple
WorkingDirectory=$DIR
Environment=FRUVER_TOKEN=$TOKEN
Environment=PLAYWRIGHT_BROWSERS_PATH=$DIR/.pw-browsers
Environment=FRUVER_DATA=$DIR/fruver_data
ExecStart=$PY $DIR/vnc_daemon.py
Restart=always
RestartSec=3
KillMode=control-group
TimeoutStopSec=8
StandardOutput=journal
StandardError=journal

[Install]
WantedBy=multi-user.target
EOF

# ---------- 安卓 VM：6GB 内存 + swap（小内存机器避免 OOM）
if command -v qemu-system-x86_64 >/dev/null 2>&1; then
  echo ">>> 配置安卓 VM 内存 6GB + swap ..."
  # 4G swap（若磁盘允许），保证 6G VM 有足够虚拟内存
  if [ ! -f /swapfile ] && command -v fallocate >/dev/null 2>&1; then
    fallocate -l 4G /swapfile 2>/dev/null && chmod 600 /swapfile && mkswap /swapfile >/dev/null 2>&1 && swapon /swapfile 2>/dev/null || true
    grep -q "/swapfile" /etc/fstab 2>/dev/null || echo "/swapfile none swap sw 0 0" >> /etc/fstab
  fi
  # 降低 swappiness，让 VM 尽量留在物理内存
  sysctl -w vm.swappiness=10 >/dev/null 2>&1 || true
  grep -q "vm.swappiness" /etc/sysctl.conf 2>/dev/null || echo "vm.swappiness=10" >> /etc/sysctl.conf
  # systemd 覆盖，确保 6G 生效（与 android_daemon.py 默认值一致）
  if [ -f /etc/systemd/system/fruver-android.service ]; then
    mkdir -p /etc/systemd/system/fruver-android.service.d
    cat > /etc/systemd/system/fruver-android.service.d/override.conf <<'EOF'
[Service]
Environment=FRUVER_ANDROID_MEM=6144M
EOF
    systemctl daemon-reload
  fi
fi

# ---------- 重启
systemctl stop fruver 2>/dev/null || true
systemctl daemon-reload
if [ "$NGINX_OK" -eq 1 ]; then
  "$NGINX_BIN" -s reload -c "$NGINX_CONF" 2>/dev/null || "$NGINX_BIN" -c "$NGINX_CONF" || true
fi
systemctl enable fruver fruver-vnc >/dev/null 2>&1 || true
systemctl restart fruver-vnc 2>/dev/null || echo "⚠️ fruver-vnc 启动失败，查看：journalctl -u fruver-vnc -e"
systemctl restart fruver 2>/dev/null || echo "（非 systemd 部署，请手动重启 server.py）"
sleep 4

# ---------- 自检
echo "自检 /health ..."
curl -s -m 8 -w "\n[HTTP %{http_code}]\n" "http://127.0.0.1:${PUBLIC_PORT}/health" || echo "健康检查失败，查看：journalctl -u fruver -e"
if [ "$NGINX_OK" -eq 1 ]; then
  echo "自检 noVNC 页面 ..."
  curl -s -o /dev/null -m 8 -w "noVNC [HTTP %{http_code}]\n" "http://127.0.0.1:${PUBLIC_PORT}/novnc/vnc.html" || true
fi

echo "================================================"
echo " ✅ 升级完成。App 的浏览页顶部会多出「VNC 模式」按钮："
echo "    - VNC 模式：操作服务器上的真实浏览器（noVNC 画面实时回传）"
echo "    - 切回「服务器网络」时自动同步远程浏览器当前网页"
echo "    - 网页默认按移动端布局渲染"
echo " 查看日志：journalctl -u fruver -f  /  journalctl -u fruver-vnc -f"
echo " 回滚：cp $DIR/server.py.bak.$TS $DIR/server.py && systemctl restart fruver"
echo "================================================"
