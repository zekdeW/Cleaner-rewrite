# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## 项目简介
Cleaner 是一个纯本地的 macOS 小工具：一键进入全屏黑屏「清洁模式」，彻底屏蔽键盘（含 Esc / 修饰键 / 媒体键）并防止鼠标触发「触发角」，方便擦屏幕和键盘；点击屏幕中央热区退出，退出即彻底结束、不驻留后台。无网络请求、无遥测、无 Xcode 工程。

## 常用命令
- **构建并打包 app**：`./build.sh`
  清理旧产物 → 用 `swiftc -O` 分别编译 `arm64-apple-macos11.0` 与 `x86_64-apple-macos10.15` 并用 `lipo` 合并为通用二进制 `Cleaner.app/Contents/MacOS/Cleaner` → 拷贝 Info.plist → 拷贝仓库内置 `Cleaner.icns`（源文件 `assets/icon_master_1024.png`，不再用 Python 生成）→ ad-hoc 签名（失败即中止）并 `xattr -d` 移除隔离属性。产物声明 `LSMinimumSystemVersion 11.0`。
- **仅做类型检查（不改文件）**：`swiftc -typecheck Cleaner.swift`
- **运行**：双击 `Cleaner.app`（首次会在「系统设置 ▸ 隐私与安全性 ▸ 辅助功能」请求授权）。
- **重新签名**（改动后系统可能拦截）：`codesign --force --sign - Cleaner.app`

## 架构（单文件 Swift + Cocoa）
全部逻辑在 `Cleaner.swift` 一个文件里，无第三方依赖，仅用 Cocoa + ApplicationServices / CoreGraphics。

- **入口**在文件底部：`NSApplication` + `AppDelegate` + `app.run()`。
- **`AppDelegate` 管生命周期**（同时是 `NSWindowDelegate`）：
  - `decideAndEnter` 检测辅助功能权限 `AXIsProcessTrusted()`；已授权直接 `enterCleanMode`，否则 `requestAccessibilityAndWait`（弹引导窗 + 主 RunLoop `.common` 模式 0.5s 轮询，用户勾选后 `enterCleanModeAfterAuthorization` 关闭引导窗并自动进入；用户手动关闭引导窗则停轮询并 `NSApp.terminate`）。
  - `enterCleanMode`：刷新各屏 Quartz 矩形、注册 `didChangeScreenParametersNotification`、`beginActivity`（阻止显示器/系统休眠）、给每个 `NSScreen` 建 `.screenSaver` 级别 `.borderless` 全屏黑窗（`isReleasedWhenClosed = false`），内容视图是 `BlackView`（局部坐标原点 0,0），中央挂 `ExitHotspot`，随后 `installEventTap`。
- **全局输入屏蔽**靠 `CGEvent.tapCreate`（`.cgSessionEventTap` + `.headInsertEventTap`）：键盘事件（keyDown / keyUp / flagsChanged / 媒体键 SystemDefined=14）直接 `return nil` 吃掉；`mouseMoved` 与 `leftMouseDragged` / `rightMouseDragged` / `otherMouseDragged` 统一被钳制在各屏四角 12px 禁区之外以防「触发角」，其余区域放行以便鼠标能到中央热区；其余事件原样 `passUnretained` 放行（不要用 `passRetained`，会泄漏）。
  - 回调必须是**顶层 C 函数** `eventTapCallback`（不能用捕获闭包）；创建 tap 时把 `self` 作为 `userInfo`（refcon）传入，回调里用 `Unmanaged<AppDelegate>.fromOpaque(refcon).takeUnretainedValue()` 取回。
  - 收到 `tapDisabledByTimeout` / `tapDisabledByUserInput` 时调 `reenableEventTap()` 立即重新启用，避免屏蔽静默失效。
  - 坐标必须统一为 **Quartz 全局坐标**（左上原点、y 向下，与 `CGEvent.location` 一致）：`refreshScreenRects()` 用纯函数 `quartzRect(fromCocoa:primaryHeight:)` 把 `NSScreen.frame` 换算后缓存到 `screenRectsQuartz`；钳制逻辑是纯函数 `clampAwayFromCorners` / `clampAwayFromHotCorners`。不要在 tap 回调里调 `NSScreen` 等 AppKit 接口（慢且可能触发 tap 超时）。
  - tap 创建失败走 `showTapFailedAlert`：先关黑窗、清理状态，再把提示窗设为 `.screenSaver` 层级后弹窗退出（否则会被黑窗盖住）。
- **命中规则**：`BlackView.hitTest` 仅当坐标落在中央 `exitHotspot.frame` 内才返回热区，其余返回自身，从而吞掉点击——既不穿透到下层 app，也不会误退出。`ExitHotspot.hitTest` 恒返回自身，避免被子视图拦截。`ExitHotspot` 用 `updateTrackingAreas()` 维护追踪区。
- **退出**：`ExitHotspot.onTap` → `scheduleExit`（主线程）→ `exitCleanMode`（停 event tap、移除屏幕通知观察者、`endActivity`、关窗、`NSApp.terminate`，不驻留）。

## 中央热区的悬停动画
`ExitHotspot` 叠放两个 `NSTextField`：`idleLabel`（"清洁模式"，常显）与 `exitLabel`（"退出"，初始透明）。`setHovering(_:)` 用 `NSAnimationContext`（duration 0.3、easeInEaseOut）让两段文字**交叉淡入淡出**（无空档），同时 `animateBackground` 用同曲线同时长把背景浮现为灰色按钮。改动画时务必保持背景与文字的曲线 / 时长一致，否则节奏错位会显得不自然。

## 关键约束
- 必须拥有「辅助功能」权限，event tap 才能创建成功；否则 `showTapFailedAlert` 并退出。
- 构建产物是 arm64 + x86_64 通用二进制，最低 macOS 11（`Info.plist` 的 `LSMinimumSystemVersion` 与之一致）；每次重建 ad-hoc 签名都会变化，辅助功能授权可能需要重新勾选。
- 涉及屏幕坐标的代码必须注意 Cocoa（左下原点 y 向上）与 Quartz（左上原点 y 向下）两套坐标系，统一走 `quartzRect` 换算。
- 无 Xcode 工程、无 Package.swift、无测试框架；改完用 `./build.sh` 重新打包验证。
- 纯本地、零上报、无网络请求，新增功能不要引入这些。
- 代码注释与 UI 文案用中文。
