#!/usr/bin/env bash
# fruver server 一键诊断：在服务器上 sudo bash diagnose.sh
echo "===== 1. 服务进程是否在跑 ====="
ps aux | grep -E "[s]erver.py|[p]ython.*fruver" || echo "❌ 没有发现 server.py 进程 —— 服务未启动"
echo
echo "===== 2. systemd 服务状态 ====="
systemctl status fruver --no-pager 2>/dev/null | head -12 || echo "未安装 fruver 服务（可能没跑 setup.sh，是直接 python 启动的）"
echo
echo "===== 3. 8899 端口是否有程序监听 ====="
if command -v ss >/dev/null 2>&1; then
  ss -tlnp | grep -E ":8899\b" || echo "❌ 8899 端口无人监听 —— 服务确实没起来"
elif command -v netstat >/dev/null 2>&1; then
  netstat -tlnp | grep ":8899" || echo "❌ 8899 端口无人监听"
fi
echo
echo "===== 4. 本机访问测试（关键）====="
curl -s -m 5 -w "\n[HTTP %{http_code}, %{time_total}s]\n" http://127.0.0.1:8899/health || echo "❌ 本机都访问不了 /health"
echo
echo "===== 5. 本机公网 IP 访问测试 ====="
PUB=$(curl -s -m 5 ifconfig.me 2>/dev/null)
echo "检测到公网 IP: $PUB"
curl -s -m 5 -w "\n[HTTP %{http_code}, %{time_total}s]\n" "http://$PUB:8899/health" || echo "❌ 公网 IP 访问失败 —— 多半是云安全组/防火墙没放行 8899"
echo
echo "===== 6. 防火墙检查 ====="
ufw status 2>/dev/null | head -5 || true
iptables -L -n 2>/dev/null | grep -E "8899|DROP|REJECT" | head -10 || true
firewall-cmd --list-ports 2>/dev/null || true
echo

echo "===== 7. 网页抓取 / DNS 劫持专项（当前问题的核心）====="
echo "-- 7.1 bing.com 的 DNS 解析（应解析到微软 IP，出现陌生 IP 即被污染）--"
getent hosts bing.com 2>/dev/null | head -3 || nslookup bing.com 2>/dev/null | head -8
echo
echo "-- 7.2 用系统 DNS 解析 bing.com 与 公共DNS 对比 --"
nslookup bing.com 8.8.8.8 2>/dev/null | grep -A4 "Name:" | head -6 || echo "nslookup 不可用"
echo
echo "-- 7.3 bing.com 重定向链（重点看 Location 是否跳到 waqy.qyoudp 之类畸形域名）--"
curl -sSIL -m 20 https://bing.com 2>&1 | grep -iE "^HTTP|^location" | head -20
echo
echo "-- 7.4 直接抓首页看返回是否正常 --"
curl -sS -m 20 -o /dev/null -w "bing.com   -> HTTP %{http_code}, 最终地址 %{url_effective}\n" https://bing.com 2>&1
curl -sS -m 20 -o /dev/null -w "example.com-> HTTP %{http_code}, 最终地址 %{url_effective}\n" https://example.com 2>&1
echo
echo "-- 7.5 服务端渲染依赖 --"
curl -s -m 5 http://127.0.0.1:8899/health 2>/dev/null | python3 -m json.tool 2>/dev/null | grep -E "version|playwright|render" || echo "读取 /health 失败（服务可能未更新到 v2）"
echo

echo "===== 诊断结束 ====="
echo "对照结果："
echo "  • 第3步无人监听 → 服务没起来，先启动：sudo systemctl restart fruver"
echo "  • 第4步本机通、第5步公网不通 → 云安全组没放行 8899，去云控制台加规则"
echo "  • 第4步本机都不通 → 看日志：journalctl -u fruver -e 或 python3 server.py 直接跑看报错"
