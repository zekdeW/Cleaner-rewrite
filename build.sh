#!/bin/bash
# Cleaner 重写版构建脚本（零 Xcode 工程，仅用 swiftc + 手写 Info.plist）
set -e

cd "$(dirname "$0")"

APP_NAME="Cleaner"
APP_PATH="Cleaner.app"
BIN_DIR="$APP_PATH/Contents/MacOS"
CONTENTS_DIR="$APP_PATH/Contents"

echo "==> 编译 $APP_NAME.swift"
mkdir -p "$BIN_DIR"
swiftc Cleaner.swift -O -o "$BIN_DIR/$APP_NAME"

echo "==> 拷贝 Info.plist"
mkdir -p "$CONTENTS_DIR"
cp Info.plist "$CONTENTS_DIR/Info.plist"

echo "==> 拷贝图标（仓库内置 Cleaner.icns，源文件见 assets/icon_master_1024.png）"
[ -f Cleaner.icns ] || { echo "    错误：缺少 Cleaner.icns"; exit 1; }
mkdir -p "$CONTENTS_DIR/Resources"
cp Cleaner.icns "$CONTENTS_DIR/Resources/Cleaner.icns"

echo "==> 自签名（ad-hoc）并移除隔离属性"
codesign --force --deep --sign - "$APP_PATH" 2>/dev/null || echo "    (codesign 不可用，跳过签名；可直接右键打开)"
xattr -dr com.apple.quarantine "$APP_PATH" 2>/dev/null || true

echo "==> 构建完成: $(pwd)/$APP_PATH"
echo "    双击打开即可。首次运行会在「系统设置 ▸ 隐私与安全性 ▸ 辅助功能」中请求授权。"
