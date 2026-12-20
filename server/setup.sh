#!/usr/bin/env bash
# fruver browser 服务器一键部署脚本
# 用法：把本脚本和 server.py、requirements.txt 放在同一目录，然后 sudo bash setup.sh

set -euo pipefail

# 脚本所在目录（server.py 必须在这里）
DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SERVICE="fruver"
UNIT="/etc/systemd/system/${SERVICE}.service"

echo "================================================"
echo " fruver browser 服务器部署"
echo " 目录: $DIR"
echo "================================================"

# 1. 检查 root
if [ "$EUID" -ne 0 ]; then
  echo "请用 root 运行：sudo bash setup.sh"
  exit 1
fi

# 2. 检查关键文件
for f in server.py requirements.txt; do
  if [ ! -f "$DIR/$f" ]; then
    echo "缺少文件：$DIR/$f ，请把 setup.sh 与 server.py、requirements.txt 放同一目录"
    exit 1
  fi
done

# 3. 交互式配置
read -rp "监听端口 [默认 8899]: " PORT
PORT="${PORT:-8899}"
read -rp "访问令牌（留空则无验证，公网建议设置）: " TOKEN
read -rp "文件自动删除小时数 [默认 24，0=不删]: " TTL
TTL="${TTL:-24}"

# 4. 安装系统依赖
echo ">>> 安装 python3 / pip / ffmpeg ..."
if command -v apt-get >/dev/null 2>&1; then
  apt-get update -y
  apt-get install -y python3 python3-pip python3-venv ffmpeg curl
elif command -v yum >/dev/null 2>&1; then
  yum install -y python3 python3-pip ffmpeg curl
elif command -v dnf >/dev/null 2>&1; then
  dnf install -y python3 python3-pip ffmpeg curl
else
  echo "未识别包管理器，请手动安装 python3、pip、ffmpeg 后重试"
  exit 1
fi

# 5. 安装 Python 依赖（优先用 venv，避免污染系统）
echo ">>> 安装 Python 依赖 ..."
if [ ! -d "$DIR/.venv" ]; then
  python3 -m venv "$DIR/.venv"
fi
"$DIR/.venv/bin/pip" install --upgrade pip -q
"$DIR/.venv/bin/pip" install -r "$DIR/requirements.txt" -q

# 6. 写 systemd 服务
echo ">>> 配置 systemd 服务 ..."
cat > "$UNIT" <<EOF
[Unit]
Description=fruver browser server
After=network-online.target
Wants=network-online.target

[Service]
Type=simple
WorkingDirectory=$DIR
Environment=FRUVER_PORT=$PORT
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

systemctl daemon-reload
systemctl enable "$SERVICE" >/dev/null 2>&1
systemctl restart "$SERVICE"

# 7. 健康检查
echo ">>> 等待服务启动 ..."
sleep 3
OK=0
for i in 1 2 3 4 5; do
  if curl -fs "http://127.0.0.1:${PORT}/health" >/dev/null 2>&1; then
    OK=1
    break
  fi
  sleep 2
done

# 8. 输出结果
IP=$(curl -s --max-time 5 ifconfig.me 2>/dev/null || hostname -I 2>/dev/null | awk '{print $1}')
echo ""
echo "================================================"
if [ "$OK" -eq 1 ]; then
  echo " ✅ 部署成功，服务已运行"
else
  echo " ⚠️  服务已启动但健康检查未通过，查看日志："
  echo "    journalctl -u $SERVICE -e"
fi
echo ""
echo " App 设置页填写："
echo "   服务器地址: $IP"
echo "   端口:       $PORT"
echo "   令牌:       ${TOKEN:-（无）}"
echo ""
echo " 常用命令："
echo "   查看状态:   systemctl status $SERVICE"
echo "   查看日志:   journalctl -u $SERVICE -f"
echo "   重启服务:   systemctl restart $SERVICE"
echo "   停止服务:   systemctl stop $SERVICE"
echo "================================================"
