#!/bin/bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
cd "$PROJECT_DIR"

echo "========================================="
echo "  Singer 一键编译与打包 (macOS Native)"
echo "========================================="

if ! command -v swift >/dev/null 2>&1; then
  echo "❌ 未检测到 Swift 编译工具！"
  echo "请在终端运行以下命令安装（仅需约 800MB，无需安装完整 Xcode）："
  echo "  xcode-select --install"
  exit 1
fi

chmod +x "$PROJECT_DIR/scripts/setup_core.sh"

# 1. 下载 sing-box 内核（若不存在）
if [[ ! -x "$PROJECT_DIR/Resources/bin/sing-box" ]]; then
  echo ""
  echo ">>> [1/5] 正在准备 sing-box 内核..."
  "$PROJECT_DIR/scripts/setup_core.sh" || echo "⚠️ 自动下载内核失败，后续可在 App 设置页内点击一键下载。"
else
  echo ">>> [1/5] 已找到内置 sing-box 内核"
fi

# 2. 生成应用图标
echo ""
echo ">>> [2/5] 正在生成 Singer 应用图标..."
ICON_FILE="$PROJECT_DIR/Resources/AppIcon.icns"
if [[ ! -f "$ICON_FILE" ]]; then
  swift "$PROJECT_DIR/scripts/generate_icon.swift" "$ICON_FILE" || echo "⚠️ 图标生成跳过，将使用默认系统图标"
fi

# 3. 编译 Release 可执行文件
echo ""
echo ">>> [3/5] 正在编译 Singer (Release)..."
swift build -c release
BIN_DIR=$(swift build -c release --show-bin-path)
EXECUTABLE="$BIN_DIR/Singer"

if [[ ! -x "$EXECUTABLE" ]]; then
  echo "❌ 编译失败，未找到产物: $EXECUTABLE"
  exit 1
fi

# 4. 组装 Singer.app
echo ""
echo ">>> [4/5] 正在组装 Singer.app..."
APP_DIR="$PROJECT_DIR/build/Singer.app"
rm -rf "$APP_DIR"
mkdir -p "$APP_DIR/Contents/MacOS"
mkdir -p "$APP_DIR/Contents/Resources/bin"

cp "$EXECUTABLE" "$APP_DIR/Contents/MacOS/Singer"
cp "$PROJECT_DIR/Resources/Info.plist" "$APP_DIR/Contents/Info.plist"

if [[ -f "$ICON_FILE" ]]; then
  cp "$ICON_FILE" "$APP_DIR/Contents/Resources/AppIcon.icns"
fi

if [[ -x "$PROJECT_DIR/Resources/bin/sing-box" ]]; then
  cp "$PROJECT_DIR/Resources/bin/sing-box" "$APP_DIR/Contents/Resources/bin/sing-box"
  chmod 755 "$APP_DIR/Contents/Resources/bin/sing-box"
fi

codesign --force --deep --sign - "$APP_DIR" >/dev/null 2>&1 || true
echo "✅ 打包完成: $APP_DIR"

# 5. 安装到 /Applications 并启动
if [[ "${NO_INSTALL:-0}" != "1" ]]; then
  echo ""
  echo ">>> [5/5] 正在安装到 /Applications/Singer.app..."
  pkill -x Singer >/dev/null 2>&1 || true
  sleep 0.5
  rm -rf "/Applications/Singer.app"
  cp -R "$APP_DIR" "/Applications/Singer.app"
  xattr -cr "/Applications/Singer.app" >/dev/null 2>&1 || true
  echo "✅ 已安装到 /Applications/Singer.app"

  if [[ "${NO_OPEN:-0}" != "1" ]]; then
    echo "🚀 正在启动 Singer..."
    open "/Applications/Singer.app"
  fi
fi

echo ""
echo "🎉 全部完成！下次可直接从「启动台」或「应用程序」打开 Singer。"
