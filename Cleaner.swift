import Cocoa
import ApplicationServices

/// Cleaner 重写版 —— 干净的「清洁模式」小工具
///
/// 功能对齐原版「Cleaner-清理清洁屏幕键盘」，并做体验优化：
///   - 一键进入全屏黑屏，覆盖所有显示器
///   - 全局彻底屏蔽键盘（含 Esc、修饰键、媒体键），方便彻底擦拭键盘
///   - 屏蔽鼠标移动与拖拽，光标到不了屏幕四角，从而不触发「触发角」
///   - 点击屏幕中央热区退出
///   - 退出即彻底结束，不驻留后台
///
/// 不含：遥测上报、评分弹窗、跨 App 联动、网络请求。纯本地、零上报。
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private var cleanWindows: [NSWindow] = []
    private var eventTap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?
    private var authWindow: NSWindow?
    private var pollTimer: Timer?
    private var activityToken: NSObjectProtocol?

    /// 各屏幕在 Quartz 全局坐标系（左上原点、y 向下，与 CGEvent.location 一致）下的矩形。
    /// 进入清洁模式及屏幕布局变化时刷新，event tap 回调直接读取，避免每次鼠标事件都调 NSScreen。
    fileprivate private(set) var screenRectsQuartz: [CGRect] = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        decideAndEnter()
    }

    // MARK: - 进入流程

    /// 已授权就直接进清洁模式；否则先引导用户授权，授权成功后自动进入
    private func decideAndEnter() {
        if AXIsProcessTrusted() {
            enterCleanMode()
        } else {
            requestAccessibilityAndWait()
        }
    }

    private func requestAccessibilityAndWait() {
        showAuthGuide()
        // 弹出系统「辅助功能」授权请求
        let opts = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(opts)
        // 用户去系统设置勾选后，这里轮询检测，成功后进入清洁模式
        let timer = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in
            if AXIsProcessTrusted() {
                self?.enterCleanModeAfterAuthorization()
            }
        }
        // 加入 .common 模式：拖动引导窗等事件跟踪期间轮询也不中断
        RunLoop.main.add(timer, forMode: .common)
        pollTimer = timer
    }

    /// 授权成功：收掉引导窗并进入清洁模式
    private func enterCleanModeAfterAuthorization() {
        pollTimer?.invalidate()
        pollTimer = nil
        if let w = authWindow {
            w.delegate = nil   // 程序关闭窗口，不触发 windowWillClose 的退出逻辑
            w.close()
            authWindow = nil
        }
        enterCleanMode()
    }

    private func showAuthGuide() {
        let w = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 460, height: 220),
            styleMask: [.titled, .closable],
            backing: .buffered, defer: false)
        w.title = "Cleaner 需要辅助功能权限"
        w.isMovableByWindowBackground = true
        w.isReleasedWhenClosed = false   // 由 AppDelegate 强引用，关闭时不自动释放
        w.delegate = self

        let label = NSTextField(wrappingLabelWithString:
            "Cleaner 要在「清洁模式」下屏蔽键盘与触发角，需要辅助功能权限。\n\n请在弹出的「系统设置 ▸ 隐私与安全性 ▸ 辅助功能」中，勾选 Cleaner，然后本窗口会自动进入清洁模式。")
        label.frame = NSRect(x: 20, y: 20, width: 420, height: 160)
        label.font = NSFont.systemFont(ofSize: 13)
        w.contentView?.addSubview(label)

        w.center()
        w.makeKeyAndOrderFront(nil)
        authWindow = w
    }

    /// 用户手动关闭授权引导窗：停止轮询并退出，不留在后台
    func windowWillClose(_ notification: Notification) {
        guard (notification.object as? NSWindow) === authWindow else { return }
        pollTimer?.invalidate()
        pollTimer = nil
        authWindow = nil
        NSApp.terminate(nil)
    }

    // MARK: - 清洁模式

    private func enterCleanMode() {
        NSApp.setActivationPolicy(.regular)
        refreshScreenRects()
        NotificationCenter.default.addObserver(
            self, selector: #selector(screenParametersDidChange),
            name: NSApplication.didChangeScreenParametersNotification, object: nil)
        beginActivity()
        for screen in NSScreen.screens {
            let win = makeBlackWindow(for: screen)
            win.orderFrontRegardless()
            cleanWindows.append(win)
        }
        NSApp.activate(ignoringOtherApps: true)
        installEventTap()
    }

    private func makeBlackWindow(for screen: NSScreen) -> NSWindow {
        let win = NSWindow(
            contentRect: screen.frame,
            styleMask: [.borderless],
            backing: .buffered, defer: false,
            screen: screen)
        win.level = .screenSaver          // 置顶，盖住菜单栏与 Dock
        win.isOpaque = true
        win.hasShadow = false
        win.backgroundColor = .black
        win.isReleasedWhenClosed = false  // 由 cleanWindows 强引用，关闭时不自动释放
        win.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]

        let size = screen.frame.size
        let cx = size.width / 2
        let cy = size.height / 2

        // 内容视图用局部坐标（原点 0,0），不要传 screen.frame（带屏幕原点偏移）
        let view = BlackView(frame: NSRect(origin: .zero, size: size))

        // 屏幕中央的「清洁模式」热区：平时是纯文字，鼠标移上去渐变浮现为灰色按钮，点它退出
        let hotspot = ExitHotspot()
        let hs = hotspot.preferredSize
        hotspot.frame = NSRect(x: cx - hs.width / 2, y: cy - hs.height / 2, width: hs.width, height: hs.height)
        hotspot.onTap = { [weak self] in self?.scheduleExit() }
        view.exitHotspot = hotspot
        view.addSubview(hotspot)
        win.contentView = view
        return win
    }

    // MARK: - 四角禁区坐标

    /// 重新计算各屏幕在 Quartz 全局坐标系下的矩形（CGEvent.location 使用该坐标系，y 向下）
    private func refreshScreenRects() {
        let screens = NSScreen.screens
        guard let primary = screens.first(where: { $0.frame.origin == .zero }) ?? screens.first else {
            screenRectsQuartz = []
            return
        }
        let primaryHeight = primary.frame.height
        screenRectsQuartz = screens.map { quartzRect(fromCocoa: $0.frame, primaryHeight: primaryHeight) }
    }

    @objc private func screenParametersDidChange() {
        refreshScreenRects()
    }

    // MARK: - 清洁模式期间的系统活动

    /// 清洁期间阻止显示器休眠 / 系统休眠，避免擦到一半黑屏进锁屏
    private func beginActivity() {
        guard activityToken == nil else { return }
        activityToken = ProcessInfo.processInfo.beginActivity(
            options: [.userInitiated, .idleDisplaySleepDisabled, .idleSystemSleepDisabled],
            reason: "清洁模式期间保持屏幕常亮")
    }

    private func endActivity() {
        if let assertion = activityToken {
            ProcessInfo.processInfo.endActivity(assertion)
            activityToken = nil
        }
    }

    // MARK: - 全局输入屏蔽

    private func installEventTap() {
        var mask: CGEventMask = 0
        mask |= 1 << CGEventType.keyDown.rawValue
        mask |= 1 << CGEventType.keyUp.rawValue
        mask |= 1 << CGEventType.flagsChanged.rawValue       // 修饰键单独变化
        mask |= 1 << systemDefinedEventType.rawValue         // 媒体键 (kCGEventSystemDefined = 14)
        mask |= 1 << CGEventType.mouseMoved.rawValue          // 鼠标移动与各类拖拽都要钳制，防「触发角」
        mask |= 1 << CGEventType.leftMouseDragged.rawValue
        mask |= 1 << CGEventType.rightMouseDragged.rawValue
        mask |= 1 << CGEventType.otherMouseDragged.rawValue

        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: mask,
            callback: eventTapCallback,
            userInfo: Unmanaged.passUnretained(self).toOpaque()) else {
            showTapFailedAlert()
            return
        }
        eventTap = tap
        runLoopSource = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        if let src = runLoopSource {
            CFRunLoopAddSource(CFRunLoopGetCurrent(), src, .commonModes)
        }
        CGEvent.tapEnable(tap: tap, enable: true)

        // 若光标在进入前就停在四角禁区内，先挪出来，避免一进来就触发「触发角」
        if let current = CGEvent(source: nil)?.location {
            let clamped = clampAwayFromHotCorners(current, screens: screenRectsQuartz, margin: cornerGuardMargin)
            if clamped != current {
                CGWarpMouseCursorPosition(clamped)
            }
        }
    }

    /// 系统因回调超时或用户输入禁用 tap 后重新启用，避免屏蔽静默失效
    fileprivate func reenableEventTap() {
        guard let tap = eventTap else { return }
        CGEvent.tapEnable(tap: tap, enable: true)
    }

    private func showTapFailedAlert() {
        // 黑窗是 .screenSaver 层级，会盖住普通层级的提示窗：先关掉黑窗及其它状态再弹窗
        closeCleanWindows()
        pollTimer?.invalidate()
        pollTimer = nil
        endActivity()
        NotificationCenter.default.removeObserver(
            self, name: NSApplication.didChangeScreenParametersNotification, object: nil)

        let a = NSAlert()
        a.messageText = "无法启用键盘屏蔽"
        a.informativeText = "请确认已在「系统设置 ▸ 隐私与安全性 ▸ 辅助功能」中允许 Cleaner，然后重新打开本应用。"
        a.window.level = .screenSaver   // 保险起见，让提示窗也置顶
        NSApp.activate(ignoringOtherApps: true)
        a.runModal()
        NSApp.terminate(nil)
    }

    private func closeCleanWindows() {
        for w in cleanWindows { w.close() }
        cleanWindows.removeAll()
    }

    private func scheduleExit() {
        DispatchQueue.main.async { [weak self] in
            self?.exitCleanMode()
        }
    }

    private func exitCleanMode() {
        if let tap = eventTap { CGEvent.tapEnable(tap: tap, enable: false) }
        if let src = runLoopSource { CFRunLoopRemoveSource(CFRunLoopGetCurrent(), src, .commonModes) }
        eventTap = nil
        runLoopSource = nil
        pollTimer?.invalidate()
        pollTimer = nil
        endActivity()
        NotificationCenter.default.removeObserver(
            self, name: NSApplication.didChangeScreenParametersNotification, object: nil)
        closeCleanWindows()
        NSApp.terminate(nil)   // 退出即彻底结束，不驻留后台
    }
}

// MARK: - 四角禁区几何（纯函数，Quartz 全局坐标：左上原点、y 向下）

/// 媒体键等系统定义事件的 CGEventType 原始值（kCGEventSystemDefined = 14，Swift 未导出为枚举 case）
private let systemDefinedEventType = CGEventType(rawValue: 14)!

/// 屏幕四角禁区宽度（点）
private let cornerGuardMargin: CGFloat = 12

/// 把 Cocoa 坐标（左下原点、y 向上）的屏幕 frame 换算为 Quartz 全局坐标（左上原点、y 向下），
/// 与 CGEvent.location 使用同一坐标系。primaryHeight 为主屏高度。
func quartzRect(fromCocoa frame: NSRect, primaryHeight: CGFloat) -> CGRect {
    CGRect(x: frame.minX, y: primaryHeight - frame.maxY, width: frame.width, height: frame.height)
}

/// 把落在矩形四角禁区（距相邻两边均小于 margin）内的点钳制到禁区边缘，其余位置原样返回。
/// 坐标为 Quartz 全局坐标（y 越小越靠上）。
func clampAwayFromCorners(_ point: CGPoint, in rect: CGRect, margin: CGFloat) -> CGPoint {
    let nearLeft = point.x < rect.minX + margin
    let nearRight = point.x > rect.maxX - margin
    let nearTop = point.y < rect.minY + margin
    let nearBottom = point.y > rect.maxY - margin
    var p = point
    if nearLeft && nearTop {
        p.x = rect.minX + margin; p.y = rect.minY + margin
    } else if nearRight && nearTop {
        p.x = rect.maxX - margin; p.y = rect.minY + margin
    } else if nearLeft && nearBottom {
        p.x = rect.minX + margin; p.y = rect.maxY - margin
    } else if nearRight && nearBottom {
        p.x = rect.maxX - margin; p.y = rect.maxY - margin
    }
    return p
}

/// 找到点所在的屏幕并钳制四角；不在任何屏幕内则原样返回
func clampAwayFromHotCorners(_ point: CGPoint, screens: [CGRect], margin: CGFloat) -> CGPoint {
    for rect in screens
    where point.x >= rect.minX && point.x <= rect.maxX && point.y >= rect.minY && point.y <= rect.maxY {
        return clampAwayFromCorners(point, in: rect, margin: margin)
    }
    return point
}

// MARK: - 视图

/// 全屏黑色覆盖层：鼠标移动与拖拽由 event tap 钳制在四角之外（防触发角）；只有点中中央热区才退出
final class BlackView: NSView {
    var exitHotspot: NSView?

    // 点中中央热区才返回它；其余区域返回 self 吞掉点击（不穿透到下层 app，也不误退出）
    override func hitTest(_ point: NSPoint) -> NSView? {
        if let hs = exitHotspot, hs.frame.contains(point) {
            return hs
        }
        return self
    }
}

/// 屏幕中央的「清洁模式」热区：常显文字，鼠标悬停时背景渐变浮现为灰色按钮，点击退出
final class ExitHotspot: NSView {
    var onTap: (() -> Void)?
    private let idleLabel = NSTextField(labelWithString: "清洁模式")
    private let exitLabel = NSTextField(labelWithString: "退出")

    /// 根据文字尺寸 + 内边距得出热区大小
    var preferredSize: NSSize {
        let w = max(idleLabel.frame.width, exitLabel.frame.width)
        let h = max(idleLabel.frame.height, exitLabel.frame.height)
        return NSSize(width: w + 72, height: h + 40)
    }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setup()
    }
    required init?(coder: NSCoder) {
        super.init(coder: coder)
        setup()
    }

    private func setup() {
        wantsLayer = true
        layer?.cornerRadius = 14
        layer?.backgroundColor = NSColor.clear.cgColor

        configure(idleLabel)
        configure(exitLabel)
        exitLabel.alphaValue = 0

        addSubview(idleLabel)
        addSubview(exitLabel)
        NSLayoutConstraint.activate([
            idleLabel.centerXAnchor.constraint(equalTo: centerXAnchor),
            idleLabel.centerYAnchor.constraint(equalTo: centerYAnchor),
            exitLabel.centerXAnchor.constraint(equalTo: centerXAnchor),
            exitLabel.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
    }

    private func configure(_ tf: NSTextField) {
        tf.font = NSFont.systemFont(ofSize: 28, weight: .medium)
        tf.textColor = NSColor(white: 0.55, alpha: 0.9)
        tf.alignment = .center
        tf.backgroundColor = .clear
        tf.wantsLayer = true
        tf.isBezeled = false
        tf.isEditable = false
        tf.sizeToFit()
        tf.translatesAutoresizingMaskIntoConstraints = false
    }

    // 追踪区随 bounds 变化自动重建，确保热区范围始终正确
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        for ta in trackingAreas { removeTrackingArea(ta) }
        let ta = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways], owner: self, userInfo: nil)
        addTrackingArea(ta)
    }

    // 所有点击都归本视图，避免被文字子视图拦截
    override func hitTest(_ point: NSPoint) -> NSView? { self }

    override func mouseEntered(with event: NSEvent) {
        setHovering(true)
    }
    override func mouseExited(with event: NSEvent) {
        setHovering(false)
    }
    override func mouseDown(with event: NSEvent) {
        onTap?()
    }

    /// 悬停态切换：背景浮现 + 两段文字交叉淡入淡出（无空档），节奏统一
    private func setHovering(_ on: Bool) {
        animateBackground(to: on ? NSColor(white: 0.3, alpha: 0.5).cgColor : NSColor.clear.cgColor)
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.3
            ctx.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            idleLabel.animator().alphaValue = on ? 0 : 1
            exitLabel.animator().alphaValue = on ? 1 : 0
        }
    }

    private func animateBackground(to color: CGColor) {
        let anim = CABasicAnimation(keyPath: "backgroundColor")
        anim.fromValue = layer?.backgroundColor
        anim.toValue = color
        anim.duration = 0.3
        anim.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        layer?.add(anim, forKey: "bgFade")
        layer?.backgroundColor = color
    }
}

// MARK: - Event Tap 回调

// CGEventTap 的 C 回调（不能是捕获闭包，故为顶层函数；业务状态经 refcon 传入的 AppDelegate 访问）
private func eventTapCallback(
    proxy: OpaquePointer,
    type: CGEventType,
    event: CGEvent,
    refcon: UnsafeMutableRawPointer?
) -> Unmanaged<CGEvent>? {
    guard let refcon = refcon else { return Unmanaged.passUnretained(event) }
    let delegate = Unmanaged<AppDelegate>.fromOpaque(refcon).takeUnretainedValue()

    // 系统禁用 tap（回调超时 / 用户输入）时立即重新启用，避免屏蔽静默失效
    if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
        delegate.reenableEventTap()
        return Unmanaged.passUnretained(event)
    }
    // 键盘事件（含 Esc、修饰键、媒体键）一律吃掉，实现彻底屏蔽
    if type == .keyDown || type == .keyUp ||
       type == .flagsChanged || type == systemDefinedEventType {
        return nil
    }
    // 鼠标移动与拖拽：钳制在屏幕四角禁区之外（防触发角），其余区域放行，让用户能移到中央按钮退出
    if type == .mouseMoved || type == .leftMouseDragged ||
       type == .rightMouseDragged || type == .otherMouseDragged {
        let loc = event.location
        let clamped = clampAwayFromHotCorners(loc, screens: delegate.screenRectsQuartz, margin: cornerGuardMargin)
        if clamped != loc {
            event.location = clamped
        }
        return Unmanaged.passUnretained(event)
    }
    // 其余事件（如鼠标点击）放行，交给窗口处理「点击退出」
    return Unmanaged.passUnretained(event)
}

// MARK: - main
let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.regular)
app.run()
