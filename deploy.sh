#!/usr/bin/env bash
# AIStudio2API 一键部署脚本
# 用法：
#   bash deploy.sh                                  # 交互式
#   bash deploy.sh --proxy socks5://172.17.0.1:7891 # 指定代理（容器视角地址）
#
# 说明：本脚本只负责把服务跑起来；登录与模型验证见 README 第 3.4 / 3.5 节。

set -euo pipefail

DIR=/opt/aistudio2api
IMAGE=ghcr.io/mag1cfall/aistudio2api:latest
PROXY_ARG=""

while [[ $# -gt 0 ]]; do
  case "$1" in
    --proxy) PROXY_ARG="$2"; shift 2 ;;
    *) echo "未知参数: $1"; exit 1 ;;
  esac
done

command -v docker >/dev/null || { echo "❌ 没装 Docker，先装 Docker"; exit 1; }

echo "== 1/4 准备目录 =="
mkdir -p "$DIR/data"
echo "   $DIR/data"

RAND_KEY="sk-aistudio-$(openssl rand -hex 12)"
RAND_PW="$(openssl rand -base64 12 | tr -dc 'A-Za-z0-9' | head -c 12)"

if [[ -f "$DIR/data/.env" && -z "${FORCE:-}" ]]; then
  echo "== 2/4 检测到已有 .env，保留原配置 =="
  echo "   （想覆盖请加 FORCE=1 再跑）"
else
  echo "== 2/4 生成 .env =="
  cat > "$DIR/data/.env" <<EOF
LISTEN_ADDR=0.0.0.0:2048
PREVIEW_LISTEN_ADDR=0.0.0.0:2050
PROXY_API_KEY=${RAND_KEY}
ADMIN_AUTH_ENABLED=true
ADMIN_USERNAME=admin
ADMIN_PASSWORD=${RAND_PW}
AUTO_START=true
WAA_BACKEND=spidermonkey
TZ=Asia/Shanghai
LOG_FILE=true
$([ -n "$PROXY_ARG" ] && echo "PROXY=${PROXY_ARG}")
EOF
  echo "   API Key   : ${RAND_KEY}"
  echo "   Admin 密码: ${RAND_PW}"
fi

echo "== 3/4 拉镜像并启动 =="
docker rm -f aistudio2api >/dev/null 2>&1 || true
docker run -d --name aistudio2api \
  --restart unless-stopped \
  --init \
  -p 127.0.0.1:2048:2048 \
  -p 127.0.0.1:2050:2050 \
  -v "$DIR/data:/data" \
  -e TZ=Asia/Shanghai \
  "$IMAGE" >/dev/null

sleep 8

echo "== 4/4 状态 =="
docker ps --filter name=aistudio2api --format '   {{.Names}} | {{.Status}} | {{.Ports}}'
echo
echo "下一步："
echo "  1) 配代理（必须支持地区，见 README 3.3），把 PROXY=... 写进 $DIR/data/.env 后 docker restart aistudio2api"
echo "  2) 登录：README 3.4（推荐 API 导入 Cookie）"
echo "  3) 启动生成服务：curl -X POST http://127.0.0.1:2048/api/control/start -H 'Cookie: aistudio_admin=...'"
echo "  4) 验证：curl -H 'Authorization: Bearer <API Key>' http://127.0.0.1:2048/v1/models"
echo
echo "管理页：http://127.0.0.1:2048 （远程请用 SSH 隧道，别直接暴露公网）"
