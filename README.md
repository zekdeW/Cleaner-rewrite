<div align="center">

# 🧽 Cleaner

**一键进入「清洁模式」——安心擦屏幕、擦键盘**

[English](README.en.md) | 简体中文

</div>

---

Cleaner 是一个纯本地的 macOS 小工具：双击打开，所有屏幕立刻变黑，键盘被彻底屏蔽（连 Esc、修饰键、媒体键都无效），鼠标也推不到屏幕四角——你可以放心大胆地擦屏幕和键盘。擦完点击屏幕中央的「退出」，应用即彻底结束，不驻留后台。

> 🔒 **隐私承诺：无网络请求、无遥测上报、无第三方依赖。全部代码就是一个 Swift 文件，可以自己编译。**

## ✨ 功能

- 🖥️ **全屏覆盖**：黑窗盖住所有显示器（含菜单栏与 Dock），跟随空间切换
- ⌨️ **彻底屏蔽键盘**：keyDown / keyUp / 修饰键 / 媒体键全部吃掉，怎么按都不怕
- 🖱️ **防触发角**：鼠标移动与拖拽都被钳制在四角 12px 禁区之外（多显示器、上下左右错位布局同样生效），「触发角」「屏保」不会误触
- 👆 **中央热区退出**：鼠标移到屏幕中央，文字渐变为按钮，点击即退出
- 💨 **退出即终结**：停掉输入监听、关闭窗口、进程直接结束，不留后台
- 🛡️ **屏蔽不静默失效**：event tap 被系统超时禁用时自动重新启用；清洁期间阻止屏幕休眠

## 📦 构建

零 Xcode 工程，只需命令行工具：

```bash
./build.sh
```

脚本会自动完成：清理旧产物 → `swiftc -O` 分别编译 arm64 / x86_64 并用 `lipo` 合并为通用二进制 → 拷贝 `Info.plist` → 拷贝仓库内置的 `Cleaner.icns` 图标 → ad-hoc 签名（失败即中止）并移除隔离属性。

其他常用操作：

```bash
# 仅做类型检查（不改文件）
swiftc -typecheck Cleaner.swift

# 改动后被系统拦截时重新签名
codesign --force --sign - Cleaner.app
```

依赖：macOS 11+（通用二进制，同时支持 Apple Silicon 与 Intel）、Xcode Command Line Tools（图标已内置，无需 Python/Pillow）。

> ⚠️ 构建使用 ad-hoc 签名：每次重新构建后签名指纹都会变化，macOS 可能要求你到「系统设置 ▸ 隐私与安全性 ▸ 辅助功能」中把 Cleaner 移除后重新勾选。

## 🚀 使用

1. 双击 `Cleaner.app`
2. 首次运行会引导你在「系统设置 ▸ 隐私与安全性 ▸ 辅助功能」中勾选 Cleaner（必须，否则无法屏蔽全局键盘）；直接关闭引导窗会退出应用，不会驻留后台
3. 勾选后自动进入全屏清洁模式
4. 擦完后把鼠标移到屏幕中央，点击浮现的「退出」按钮

## 🏗️ 工作原理

单文件 `Cleaner.swift`，仅用 Cocoa + ApplicationServices / CoreGraphics：

| 模块 | 实现 |
|---|---|
| 覆盖层 | 每个 `NSScreen` 一个 `.screenSaver` 级别的无边框黑窗 |
| 键盘屏蔽 | `CGEvent.tapCreate` 在事件流头部拦截，键盘/媒体键事件直接丢弃 |
| 防触发角 | event tap 改写 `mouseMoved` 与各类拖拽事件的坐标，按 Quartz 全局坐标把光标钳制在各屏四角禁区外 |
| 屏蔽自愈 | 收到 `tapDisabledByTimeout` / `tapDisabledByUserInput` 时立即重新启用 event tap |
| 退出热区 | `hitTest` 只放行中央区域点击，其余点击被覆盖层吞掉 |
| 权限 | `AXIsProcessTrusted()` 检测辅助功能权限，0.5s 轮询等待授权 |

## 📁 项目结构

```
Cleaner-rewrite/
├── Cleaner.swift             # 全部逻辑（约 470 行）
├── Info.plist                # 手写 bundle 配置
├── build.sh                  # 一键构建脚本
├── Cleaner.icns              # 应用图标（构建时直接使用）
├── assets/
│   └── icon_master_1024.png  # 图标 1024 母版（四角透明）
├── make_icon.py              # 旧版占位图标生成脚本（已弃用，仅留档）
└── .gitignore
```

## 📄 许可

[MIT](LICENSE)
