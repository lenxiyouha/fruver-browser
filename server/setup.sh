#!/usr/bin/env bash
# fruver browser 服务器一键部署脚本（v2.1.0+5）
# 功能：服务器渲染代理 + 下载/视频离线转码 + VNC 模式（服务器真实浏览器 + noVNC）
# 用法：把本脚本和 server.py、vnc_daemon.py、requirements.txt 放在同一目录，
#       然后 sudo bash setup.sh

set -euo pipefail

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SERVICE="fruver"
UNIT="/etc/systemd/system/${SERVICE}.service"
VNC_UNIT="/etc/systemd/system/fruver-vnc.service"
INNER_PORT=8898

echo "================================================"
echo " fruver browser 服务器部署 v2.1.0（含 VNC 模式）"
echo " 目录: $DIR"
echo "================================================"

# 1. 检查 root
if [ "$EUID" -ne 0 ]; then
  echo "请用 root 运行：sudo bash setup.sh"
  exit 1
fi

# 2. 检查关键文件
for f in server.py vnc_daemon.py requirements.txt; do
  if [ ! -f "$DIR/$f" ]; then
    echo "缺少文件：$DIR/$f ，请把 setup.sh 与 server.py、vnc_daemon.py、requirements.txt 放同一目录"
    exit 1
  fi
done

# 3. 交互式配置
read -rp "对外监听端口 [默认 8899]: " PORT
PORT="${PORT:-8899}"
read -rp "访问令牌（留空则无验证，公网建议设置）: " TOKEN
read -rp "文件自动删除小时数 [默认 24，0=不删]: " TTL
TTL="${TTL:-24}"

# 4. 安装系统依赖
echo ">>> 安装系统依赖（python3 / ffmpeg / nginx / xvfb / x11vnc / noVNC / 中文字体）..."
if command -v apt-get >/dev/null 2>&1; then
  export DEBIAN_FRONTEND=noninteractive
  apt-get update -y -qq
  apt-get install -y -qq python3 python3-pip python3-venv ffmpeg curl nginx \
    xvfb x11vnc novnc websockify fonts-wqy-zenhei
elif command -v yum >/dev/null 2>&1; then
  yum install -y python3 python3-pip ffmpeg curl nginx xorg-x11-server-Xvfb x11vnc \
    python3-websockify wqy-zenhei-fonts || true
elif command -v dnf >/dev/null 2>&1; then
  dnf install -y python3 python3-pip ffmpeg curl nginx xorg-x11-server-Xvfb x11vnc \
    python3-websockify wqy-zenhei-fonts || true
else
  echo "未识别包管理器，请手动安装 python3、pip、ffmpeg、nginx、xvfb、x11vnc、noVNC 后重试"
  exit 1
fi
[ -d /usr/share/novnc ] && chmod -R a+rX /usr/share/novnc || true

# 5. 安装 Python 依赖（优先用 venv，避免污染系统）
echo ">>> 安装 Python 依赖 ..."
if [ ! -d "$DIR/.venv" ]; then
  python3 -m venv "$DIR/.venv"
fi
"$DIR/.venv/bin/pip" install --upgrade pip -q
"$DIR/.venv/bin/pip" install -r "$DIR/requirements.txt" -q

# 6. 安装 Playwright Chromium（渲染核心 + VNC 浏览器共用）
echo ">>> 安装 Playwright Chromium（约 150MB，首次需几分钟）..."
export PLAYWRIGHT_BROWSERS_PATH="$DIR/.pw-browsers"
if command -v apt-get >/dev/null 2>&1; then
  "$DIR/.venv/bin/python" -m playwright install --with-deps chromium 2>&1 | tail -3 || \
    "$DIR/.venv/bin/python" -m playwright install chromium 2>&1 | tail -3 || true
else
  "$DIR/.venv/bin/python" -m playwright install chromium 2>&1 | tail -3 || true
fi

# 7. nginx：统一监听对外端口，/vnc-ws 与 /novnc/ 给 VNC，其余转给 Flask
echo ">>> 配置 nginx 端口分流 ..."
NGINX_OK=0
if [ -d /www/server/panel/vhost/nginx ] && [ -x /www/server/nginx/sbin/nginx ]; then
  NGINX_BIN=/www/server/nginx/sbin/nginx
  NGINX_CONF=/www/server/nginx/conf/nginx.conf
  NGINX_CONF_FILE=/www/server/panel/vhost/nginx/fruver.conf
elif [ -d /etc/nginx/conf.d ] && command -v nginx >/dev/null 2>&1; then
  NGINX_BIN=$(command -v nginx)
  NGINX_CONF=/etc/nginx/nginx.conf
  NGINX_CONF_FILE=/etc/nginx/conf.d/fruver.conf
fi

if [ -n "${NGINX_CONF_FILE:-}" ]; then
  cat > "$NGINX_CONF_FILE" <<EOF
# fruver browser 统一入口（v2.1.0）：
#   /vnc-ws -> websockify(127.0.0.1:6080)  /novnc/ -> noVNC 静态页面
#   其余请求 -> fruver Flask(127.0.0.1:${INNER_PORT})
server {
    listen ${PORT};
    server_name _;
    client_max_body_size 20m;

    location = /vnc-ws {
        proxy_pass http://127.0.0.1:6080;
        proxy_http_version 1.1;
        proxy_set_header Upgrade \$http_upgrade;
        proxy_set_header Connection "upgrade";
        proxy_set_header Host \$host;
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
        proxy_pass http://127.0.0.1:${INNER_PORT};
        proxy_http_version 1.1;
        proxy_set_header Host \$http_host;
        proxy_set_header X-Real-IP \$remote_addr;
        proxy_set_header X-Forwarded-For \$proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto \$scheme;
        proxy_set_header Range \$http_range;
        proxy_set_header If-Range \$http_if_range;
        proxy_read_timeout 300s;
        proxy_send_timeout 300s;
        proxy_buffering off;
        proxy_request_buffering off;
    }
}
EOF
  if "$NGINX_BIN" -t -c "$NGINX_CONF" >/tmp/fruver_nginx_test.log 2>&1; then
    NGINX_OK=1
  else
    echo "⚠️ nginx 配置校验失败（VNC 模式将不可用，其余功能正常）："
    tail -5 /tmp/fruver_nginx_test.log || true
    rm -f "$NGINX_CONF_FILE"
  fi
fi

# 8. 写 systemd 服务
echo ">>> 配置 systemd 服务 ..."
if [ "$NGINX_OK" -eq 1 ]; then
  APP_HOST=127.0.0.1
  APP_PORT=$INNER_PORT
else
  APP_HOST=0.0.0.0
  APP_PORT=$PORT
fi
cat > "$UNIT" <<EOF
[Unit]
Description=fruver browser server
After=network-online.target
Wants=network-online.target

[Service]
Type=simple
WorkingDirectory=$DIR
Environment=PLAYWRIGHT_BROWSERS_PATH=$DIR/.pw-browsers
Environment=FRUVER_HOST=$APP_HOST
Environment=FRUVER_PORT=$APP_PORT
Environment=FRUVER_TOKEN=$TOKEN
Environment=FRUVER_TTL_HOURS=$TTL
ExecStart=$DIR/.venv/bin/python3 $DIR/server.py
Restart=always
RestartSec=3
StandardOutput=journal
StandardError=journal

[Install]
WantedBy=multi-user.target
EOF

cat > "$VNC_UNIT" <<EOF
[Unit]
Description=fruver VNC browser (Chromium on Xvfb + noVNC backend)
After=network.target

[Service]
Type=simple
WorkingDirectory=$DIR
Environment=PLAYWRIGHT_BROWSERS_PATH=$DIR/.pw-browsers
Environment=FRUVER_TOKEN=$TOKEN
Environment=FRUVER_DATA=$DIR/fruver_data
ExecStart=$DIR/.venv/bin/python3 $DIR/vnc_daemon.py
Restart=always
RestartSec=3
KillMode=control-group
TimeoutStopSec=8
StandardOutput=journal
StandardError=journal

[Install]
WantedBy=multi-user.target
EOF

systemctl daemon-reload
systemctl enable "$SERVICE" >/dev/null 2>&1 || true
systemctl enable fruver-vnc >/dev/null 2>&1 || true

# 9. 启动 nginx + 服务
if [ "$NGINX_OK" -eq 1 ]; then
  systemctl enable nginx >/dev/null 2>&1 || true
  if systemctl is-active --quiet nginx; then
    "$NGINX_BIN" -s reload -c "$NGINX_CONF" || "$NGINX_BIN" -c "$NGINX_CONF" || true
  else
    "$NGINX_BIN" -c "$NGINX_CONF" || systemctl start nginx || true
  fi
fi
systemctl restart "$SERVICE"
systemctl restart fruver-vnc || true

# 10. 健康检查
echo ">>> 等待服务启动 ..."
sleep 4
OK=0
for i in 1 2 3 4 5; do
  if curl -fs "http://127.0.0.1:${PORT}/health" >/dev/null 2>&1; then
    OK=1
    break
  fi
  sleep 2
done

# 11. 输出结果
IP=$(curl -s --max-time 5 ifconfig.me 2>/dev/null || hostname -I 2>/dev/null | awk '{print $1}')
echo ""
echo "================================================"
if [ "$OK" -eq 1 ]; then
  echo " ✅ 部署成功，服务已运行"
else
  echo " ⚠️  服务已启动但健康检查未通过，查看日志："
  echo "    journalctl -u $SERVICE -e   /   journalctl -u fruver-vnc -e"
fi
echo ""
echo " App 设置页填写："
echo "   服务器地址: $IP"
echo "   端口:       $PORT"
echo "   令牌:       ${TOKEN:-（无）}"
echo ""
echo " App 浏览页模式：本机网络 / 服务器网络 / VNC 模式"
echo " 常用命令："
echo "   查看状态:   systemctl status $SERVICE fruver-vnc"
echo "   查看日志:   journalctl -u $SERVICE -f   /   journalctl -u fruver-vnc -f"
echo "   重启服务:   systemctl restart $SERVICE fruver-vnc"
echo "================================================"
