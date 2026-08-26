# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## 项目简介
Cleaner 是一个纯本地的 macOS 小工具：一键进入全屏黑屏「清洁模式」，彻底屏蔽键盘（含 Esc / 修饰键 / 媒体键）并防止鼠标触发「触发角」，方便擦屏幕和键盘；点击屏幕中央热区退出，退出即彻底结束、不驻留后台。无网络请求、无遥测、无 Xcode 工程。

## 常用命令
- **构建并打包 app**：`./build.sh`
  用 `swiftc -O` 编译 `Cleaner.swift` → `Cleaner.app/Contents/MacOS/Cleaner`，拷贝 Info.plist，拷贝仓库内置 `Cleaner.icns`（源文件 `assets/icon_master_1024.png`，不再用 Python 生成），最后 ad-hoc 签名并 `xattr -d` 移除隔离属性。
- **仅做类型检查（不改文件）**：`swiftc -typecheck Cleaner.swift`
- **运行**：双击 `Cleaner.app`（首次会在「系统设置 ▸ 隐私与安全性 ▸ 辅助功能」请求授权）。
- **重新签名**（改动后系统可能拦截）：`codesign --force --deep --sign - Cleaner.app`

## 架构（单文件 Swift + Cocoa）
全部逻辑在 `Cleaner.swift` 一个文件里，无第三方依赖，仅用 Cocoa + ApplicationServices / CoreGraphics。

- **入口**在文件底部：`NSApplication` + `AppDelegate` + `app.run()`。
- **`AppDelegate` 管生命周期**：
  - `decideAndEnter` 检测辅助功能权限 `AXIsProcessTrusted()`；已授权直接 `enterCleanMode`，否则 `requestAccessibilityAndWait`（弹引导窗 + 0.5s 轮询，用户勾选后自动进入）。
  - `enterCleanMode` 给每个 `NSScreen` 建一个 `.screenSaver` 级别、`.borderless` 全屏黑窗，内容视图是 `BlackView`，中央挂 `ExitHotspot`，随后 `installEventTap`。
- **全局输入屏蔽**靠 `CGEvent.tapCreate`（`.cgSessionEventTap` + `.headInsertEventTap`）：键盘事件（keyDown / keyUp / flagsChanged / 媒体键 SystemDefined=14）直接 `return nil` 吃掉；`mouseMoved` 被钳制在每块屏幕四角 12px 禁区之外以防「触发角」，其余区域放行以便鼠标能到中央热区。
  - 回调必须是**顶层 C 函数** `eventTapCallback`（不能用捕获闭包），业务回调用模块级单例 `AppDelegate.shared`。
- **命中规则**：`BlackView.hitTest` 仅当坐标落在中央 `exitHotspot.frame` 内才返回热区，其余返回自身，从而吞掉点击——既不穿透到下层 app，也不会误退出。`ExitHotspot.hitTest` 恒返回自身，避免被子视图拦截。
- **退出**：`ExitHotspot.onTap` → `scheduleExit`（主线程）→ `exitCleanMode`（停 event tap、关窗、`NSApp.terminate`，不驻留）。

## 中央热区的悬停动画
`ExitHotspot` 叠放两个 `NSTextField`：`idleLabel`（"清洁模式"，常显）与 `exitLabel`（"退出"，初始透明）。`setHovering(_:)` 用 `NSAnimationContext`（duration 0.3、easeInEaseOut）让两段文字**交叉淡入淡出**（无空档），同时 `animateBackground` 用同曲线同时长把背景浮现为灰色按钮。改动画时务必保持背景与文字的曲线 / 时长一致，否则节奏错位会显得不自然。

## 关键约束
- 必须拥有「辅助功能」权限，event tap 才能创建成功；否则 `showTapFailedAlert` 并退出。
- 无 Xcode 工程、无 Package.swift、无测试框架；改完用 `./build.sh` 重新打包验证。
- 纯本地、零上报、无网络请求，新增功能不要引入这些。
- 代码注释与 UI 文案用中文。
