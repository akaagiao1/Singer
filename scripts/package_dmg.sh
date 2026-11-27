#!/bin/bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
BUILD_DIR="$PROJECT_DIR/build"
APP_BUNDLE="$BUILD_DIR/Singer.app"
DMG_PATH="$BUILD_DIR/Singer-macOS-arm64.dmg"
ZIP_PATH="$BUILD_DIR/Singer-macOS-arm64.zip"

if [[ ! -d "$APP_BUNDLE" ]]; then
  echo "❌ 未找到 $APP_BUNDLE，请先运行 ./scripts/build_and_run.sh"
  exit 1
fi

STAGING_DIR=$(mktemp -d)
trap 'rm -rf "$STAGING_DIR"' EXIT

cp -R "$APP_BUNDLE" "$STAGING_DIR/Singer.app"
ln -s /Applications "$STAGING_DIR/Applications"

cat > "$STAGING_DIR/首次打开说明.txt" <<'EOF'
Singer 安装与首次打开说明
=========================

1. 将 Singer.app 拖入旁边的 Applications（应用程序）文件夹中。
2. 因本开源版本未使用付费 Apple 开发者证书签名，首次打开前请先打开 Mac 的「终端」，执行下面这行命令解除系统隔离标记：

   xattr -cr /Applications/Singer.app

3. 之后即可像普通软件一样，从「应用程序」或「启动台」直接双击打开 Singer！
EOF

rm -f "$DMG_PATH" "$ZIP_PATH"

echo "💿 正在生成 DMG 安装包: $DMG_PATH"
hdiutil create \
  -volname "Singer" \
  -srcfolder "$STAGING_DIR" \
  -ov \
  -format UDZO \
  "$DMG_PATH"

echo "🗜️ 正在生成 ZIP 备份包: $ZIP_PATH"
ditto -c -k --sequesterRsrc --keepParent "$APP_BUNDLE" "$ZIP_PATH"

ls -lh "$DMG_PATH" "$ZIP_PATH"
echo "✅ 云端安装包打包完成！"
