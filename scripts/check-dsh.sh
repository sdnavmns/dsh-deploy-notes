#!/usr/bin/env bash
# check-dsh.sh — dsh 部署验活脚本
#
# 检查 dsh + 鉴权代理 + 隧道是否正常：
#   1. dsh 本地端口可达（默认 127.0.0.1:3080）
#   2. 鉴权代理本地端口可达（默认 127.0.0.1:8092）
#   3. 公网地址无凭证时应返回 403 或跳转 /login（不能直接 200 裸奔）
#   4. 带 X-Bridge-Key 时应返回 200，且用 --compressed 解压验证（防 gzip 白屏）
#
# 用法：
#   DSH_URL=https://dsh.example.com BRIDGE_KEY=<密钥> ./check-dsh.sh
# 密钥只从环境变量读，不写进脚本、不进仓库。
set -u

DSH_HOST="${DSH_HOST:-127.0.0.1}"
DSH_PORT="${DSH_PORT:-3080}"
PROXY_PORT="${PROXY_PORT:-8092}"
DSH_URL="${DSH_URL:-}"
BRIDGE_KEY="${BRIDGE_KEY:-}"

fail=0
ok()  { echo "OK   $1"; }
bad() { echo "FAIL $1"; fail=1; }

# 本地检查：只要能拿到 HTTP 状态码就算可达（302/403 也算活着，
# 因为 dsh 根路径未登录时不一定返回 200）
check_local() { # $1=名字 $2=地址
  local code
  code=$(curl -s -o /dev/null -w '%{http_code}' --max-time 5 "$2" || true)
  if [ -n "$code" ] && [ "$code" != "000" ]; then
    ok "$1 可达（HTTP $code）"
  else
    bad "$1 不可达（curl 连接失败）"
  fi
}

check_local "dsh 本地 ${DSH_HOST}:${DSH_PORT}" "http://${DSH_HOST}:${DSH_PORT}/"
check_local "鉴权代理本地 ${DSH_HOST}:${PROXY_PORT}" "http://${DSH_HOST}:${PROXY_PORT}/"

# 公网检查：只在给了 DSH_URL 时做
if [ -n "$DSH_URL" ]; then
  code=$(curl -s -o /dev/null -w '%{http_code}' --max-time 10 "$DSH_URL/")
  if [ "$code" = "403" ] || [ "$code" = "302" ]; then
    ok "公网无凭证返回 $code（鉴权在工作）"
  else
    bad "公网无凭证返回 $code，期望 403 或 302（可能鉴权失效）"
  fi

  if [ -n "$BRIDGE_KEY" ]; then
    # 用 --compressed 解压后验证：gzip 头转发错了会导致浏览器白屏，
    # 普通 curl 看不出来，必须解压后看状态码。
    code=$(curl -s -o /dev/null -w '%{http_code}' --compressed --max-time 10 \
      -H "X-Bridge-Key: $BRIDGE_KEY" "$DSH_URL/")
    if [ "$code" = "200" ]; then
      ok "公网带密钥返回 200（解压验证通过）"
    else
      bad "公网带密钥返回 $code，期望 200"
    fi
  else
    echo "SKIP 带密钥检查：未设置 BRIDGE_KEY"
  fi
else
  echo "SKIP 公网检查：未设置 DSH_URL"
fi

if [ "$fail" -eq 0 ]; then
  echo "全部通过"
else
  echo "有检查失败，见上"
fi
exit "$fail"
