#!/bin/bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
BIN_DIR="$PROJECT_DIR/Resources/bin"
TARGET_BIN="$BIN_DIR/sing-box"

ARCH_ARG="${1:-$(uname -m)}"
case "$ARCH_ARG" in
  arm64|aarch64)
    SB_ARCH="darwin-arm64"
    ;;
  x86_64|amd64)
    SB_ARCH="darwin-amd64"
    ;;
  *)
    echo "❌ 不支持的架构: $ARCH_ARG"
    exit 1
    ;;
esac

mkdir -p "$BIN_DIR"

if [[ -x "$TARGET_BIN" ]]; then
  echo "✅ 已存在 sing-box 内核: $TARGET_BIN"
  "$TARGET_BIN" version || true
  exit 0
fi

echo "🔍 正在获取最新版 sing-box ($SB_ARCH) 下载地址..."
FALLBACK_VERSION="1.12.12"
DOWNLOAD_URL=""

if command -v curl >/dev/null 2>&1; then
  API_JSON=$(curl -fsSL --connect-timeout 10 --max-time 20 "https://api.github.com/repos/SagerNet/sing-box/releases/latest" || true)
  if [[ -n "$API_JSON" ]]; then
    DOWNLOAD_URL=$(echo "$API_JSON" | grep -oE "https://github\.com/SagerNet/sing-box/releases/download/[^\"]+${SB_ARCH}\.tar\.gz" | head -n 1 || true)
  fi
fi

if [[ -z "$DOWNLOAD_URL" ]]; then
  echo "⚠️ GitHub API 查询失败，使用备用稳定版本 v${FALLBACK_VERSION}"
  DOWNLOAD_URL="https://github.com/SagerNet/sing-box/releases/download/v${FALLBACK_VERSION}/sing-box-${FALLBACK_VERSION}-${SB_ARCH}.tar.gz"
fi

echo "⬇️ 正在下载: $DOWNLOAD_URL"
TMP_DIR=$(mktemp -d)
trap 'rm -rf "$TMP_DIR"' EXIT

ARCHIVE="$TMP_DIR/sing-box.tar.gz"
if ! curl -fL --retry 3 --connect-timeout 15 --max-time 120 "$DOWNLOAD_URL" -o "$ARCHIVE"; then
  echo "⚠️ 官方直连下载失败，尝试通过 ghproxy 镜像加速下载..."
  MIRROR_URL="https://ghfast.top/${DOWNLOAD_URL}"
  curl -fL --retry 2 --connect-timeout 15 --max-time 120 "$MIRROR_URL" -o "$ARCHIVE"
fi

tar -xzf "$ARCHIVE" -C "$TMP_DIR"
EXTRACTED_BIN=$(find "$TMP_DIR" -type f -name "sing-box" | head -n 1)

if [[ -z "$EXTRACTED_BIN" ]]; then
  echo "❌ 压缩包内未找到 sing-box 可执行文件"
  exit 1
fi

cp "$EXTRACTED_BIN" "$TARGET_BIN"
chmod 755 "$TARGET_BIN"

echo "✅ sing-box 内核就绪:"
"$TARGET_BIN" version || true
