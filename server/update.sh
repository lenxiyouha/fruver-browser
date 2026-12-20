#!/usr/bin/env bash
# fruver server 一键升级脚本（v2.0.0+2：Playwright 真实浏览器渲染 + 图片内联）
# 解决：网页版本旧、UI 乱、图片打不开、网页打不开
# 用法：在服务器上 sudo bash fruver-update.sh
set -euo pipefail

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BASE="https://raw.githubusercontent.com/lenxiyouha/fruver-browser/main/server"
VENV="$DIR/.venv"
PY="$VENV/bin/python3"
PIP="$VENV/bin/pip"

echo "================================================"
echo " fruver server 升级到 v2.0.0+2（真实浏览器渲染）"
echo " 目录: $DIR"
echo "================================================"

if [ "$EUID" -ne 0 ]; then
  echo "请用 root 运行：sudo bash update.sh"
  exit 1
fi

# 0. 确保 venv 存在
if [ ! -x "$PY" ]; then
  echo "未发现 .venv，请先运行 setup.sh 完成初始安装"
  exit 1
fi

# 1. 备份
TS=$(date +%Y%m%d_%H%M%S)
cp "$DIR/server.py" "$DIR/server.py.bak.$TS"
cp "$DIR/requirements.txt" "$DIR/requirements.txt.bak.$TS" 2>/dev/null || true
echo "已备份旧文件（.bak.$TS）"

# 2. 下载新文件（多源兜底）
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

echo "下载 server.py ..."
download "server.py" "$DIR/server.py.new" || { echo "❌ server.py 下载失败，已保留原文件"; exit 1; }
echo "下载 requirements.txt ..."
download "requirements.txt" "$DIR/requirements.txt.new" || { echo "⚠️ requirements 下载失败，跳过依赖更新"; rm -f "$DIR/requirements.txt.new"; }

# 3. 语法校验后替换
if ! python3 -c "import ast; ast.parse(open('$DIR/server.py.new').read())" 2>/dev/null; then
  echo "❌ 新 server.py 语法校验失败，已保留原文件"
  rm -f "$DIR/server.py.new"
  exit 1
fi
mv "$DIR/server.py.new" "$DIR/server.py"
[ -f "$DIR/requirements.txt.new" ] && mv "$DIR/requirements.txt.new" "$DIR/requirements.txt"
echo "文件已更新"

# 4. 安装 Python 依赖
echo "安装 Python 依赖（含 playwright）..."
"$PIP" install -q --upgrade pip
"$PIP" install -q -r "$DIR/requirements.txt"

# 5. 安装 Playwright Chromium 浏览器（渲染核心）
echo "安装 Playwright Chromium（约 150MB，首次需几分钟）..."
PLAYWRIGHT_BROWSERS_PATH="${PLAYWRIGHT_BROWSERS_PATH:-$DIR/.pw-browsers}" \
  "$PY" -m playwright install chromium 2>&1 | tail -5 || echo "⚠️ Chromium 安装可能未完成，服务将回退到静态重写模式"

# 6. 更新 systemd 服务，注入 Playwright 浏览器路径与渲染开关
UNIT="/etc/systemd/system/fruver.service"
if [ -f "$UNIT" ]; then
  # 确保 Environment 里有 PLAYWRIGHT_BROWSERS_PATH（幂等）
  if ! grep -q "PLAYWRIGHT_BROWSERS_PATH" "$UNIT"; then
    sed -i "/^\[Service\]/a Environment=PLAYWRIGHT_BROWSERS_PATH=$DIR/.pw-browsers" "$UNIT"
    echo "已更新 systemd 环境变量"
    systemctl daemon-reload
  fi
fi

# 7. 重启服务
echo "重启 fruver 服务..."
systemctl restart fruver 2>/dev/null || echo "（非 systemd 部署，请手动重启 server.py）"
sleep 4

# 8. 自检
echo "自检 /health ..."
curl -s -m 6 -w "\n[HTTP %{http_code}]\n" http://127.0.0.1:8899/health || echo "健康检查失败，查看：journalctl -u fruver -e"

echo "================================================"
echo " ✅ 升级完成。回 App 重新加载网页，图片和 UI 应正常。"
echo " 渲染开关：环境变量 FRUVER_RENDER=0 可关闭（回退静态重写）"
echo " 如需回滚：cp $DIR/server.py.bak.$TS $DIR/server.py && systemctl restart fruver"
echo "================================================"
