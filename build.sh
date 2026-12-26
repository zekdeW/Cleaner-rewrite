#!/bin/bash
# Cleaner 重写版构建脚本（零 Xcode 工程，仅用 swiftc + 手写 Info.plist）
set -euo pipefail

cd "$(dirname "$0")"

APP_NAME="Cleaner"
APP_PATH="Cleaner.app"
CONTENTS_DIR="$APP_PATH/Contents"
BIN_DIR="$CONTENTS_DIR/MacOS"

# 通用二进制（Apple Silicon + Intel）：arm64 最低 macOS 11，x86_64 最低 macOS 10.15
ARM64_TARGET="arm64-apple-macos11.0"
X86_64_TARGET="x86_64-apple-macos10.15"

TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT

echo "==> 清理旧产物"
rm -rf "$APP_PATH"
mkdir -p "$BIN_DIR" "$CONTENTS_DIR/Resources"

echo "==> 编译 $APP_NAME.swift（arm64 + x86_64）"
swiftc Cleaner.swift -O -target "$ARM64_TARGET" -o "$TMP_DIR/$APP_NAME-arm64"
swiftc Cleaner.swift -O -target "$X86_64_TARGET" -o "$TMP_DIR/$APP_NAME-x86_64"

echo "==> 合并通用二进制"
lipo -create -output "$BIN_DIR/$APP_NAME" "$TMP_DIR/$APP_NAME-arm64" "$TMP_DIR/$APP_NAME-x86_64"

echo "==> 拷贝 Info.plist"
cp Info.plist "$CONTENTS_DIR/Info.plist"

echo "==> 拷贝图标（仓库内置 Cleaner.icns，源文件见 assets/icon_master_1024.png）"
[ -f Cleaner.icns ] || { echo "    错误：缺少 Cleaner.icns" >&2; exit 1; }
cp Cleaner.icns "$CONTENTS_DIR/Resources/Cleaner.icns"

echo "==> 自签名（ad-hoc）并移除隔离属性"
if ! codesign --force --sign - "$APP_PATH"; then
    echo "    错误：codesign 签名失败" >&2
    exit 1
fi
xattr -dr com.apple.quarantine "$APP_PATH" 2>/dev/null || true

echo "==> 构建完成: $(pwd)/$APP_PATH ($(lipo -archs "$BIN_DIR/$APP_NAME"))"
echo "    双击打开即可。首次运行会在「系统设置 ▸ 隐私与安全性 ▸ 辅助功能」中请求授权。"
echo "    注意：每次重新构建后签名会变化，可能需要在「辅助功能」中重新勾选 Cleaner。"
