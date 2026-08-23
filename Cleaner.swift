import Cocoa
import ApplicationServices

/// Cleaner 重写版 —— 干净的「清洁模式」小工具
///
/// 功能对齐原版「Cleaner-清理清洁屏幕键盘」，并做体验优化：
///   - 一键进入全屏黑屏，覆盖所有显示器
///   - 全局彻底屏蔽键盘（含 Esc、修饰键、媒体键），方便彻底擦拭键盘
///   - 屏蔽鼠标移动，鼠标到不了屏幕四角，从而不触发「触发角」
///   - 点击屏幕任意位置退出
///   - 退出即彻底结束，不驻留后台
///
/// 不含：遥测上报、评分弹窗、跨 App 联动、网络请求。纯本地、零上报。
final class AppDelegate: NSObject, NSApplicationDelegate {
    static var shared: AppDelegate?

    private var cleanWindows: [NSWindow] = []
    private var eventTap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?
    private var authWindow: NSWindow?
    private var pollTimer: Timer?

    func applicationDidFinishLaunching(_ notification: Notification) {
        AppDelegate.shared = self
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
        pollTimer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            if AXIsProcessTrusted() {
                self?.pollTimer?.invalidate()
                self?.pollTimer = nil
                self?.authWindow?.orderOut(nil)
                self?.authWindow = nil
                self?.enterCleanMode()
            }
        }
    }

    private func showAuthGuide() {
        let w = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 460, height: 220),
            styleMask: [.titled, .closable],
            backing: .buffered, defer: false)
        w.title = "Cleaner 需要辅助功能权限"
        w.isMovableByWindowBackground = true

        let label = NSTextField(wrappingLabelWithString:
            "Cleaner 要在「清洁模式」下屏蔽键盘与触发角，需要辅助功能权限。\n\n请在弹出的「系统设置 ▸ 隐私与安全性 ▸ 辅助功能」中，勾选 Cleaner，然后本窗口会自动进入清洁模式。")
        label.frame = NSRect(x: 20, y: 20, width: 420, height: 160)
        label.font = NSFont.systemFont(ofSize: 13)
        w.contentView?.addSubview(label)

        w.center()
        w.makeKeyAndOrderFront(nil)
        authWindow = w
    }

    // MARK: - 清洁模式

    private func enterCleanMode() {
        NSApp.setActivationPolicy(.regular)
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
        win.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]

        let size = screen.frame.size
        let cx = size.width / 2
        let cy = size.height / 2

        let view = BlackView(frame: screen.frame)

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

    // MARK: - 全局输入屏蔽

    private func installEventTap() {
        var mask: CGEventMask = 0
        mask |= 1 << CGEventType.keyDown.rawValue
        mask |= 1 << CGEventType.keyUp.rawValue
        mask |= 1 << CGEventType.flagsChanged.rawValue   // 修饰键单独变化
        mask |= 1 << CGEventType(rawValue: 14)!.rawValue // 媒体键 (kCGEventSystemDefined)
        mask |= 1 << CGEventType.mouseMoved.rawValue      // 吃掉鼠标移动，阻止「触发角」

        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: mask,
            callback: eventTapCallback,
            userInfo: nil) else {
            showTapFailedAlert()
            return
        }
        eventTap = tap
        runLoopSource = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        if let src = runLoopSource {
            CFRunLoopAddSource(CFRunLoopGetCurrent(), src, .commonModes)
        }
        CGEvent.tapEnable(tap: tap, enable: true)
    }

    private func showTapFailedAlert() {
        let a = NSAlert()
        a.messageText = "无法启用键盘屏蔽"
        a.informativeText = "请确认已在「系统设置 ▸ 隐私与安全性 ▸ 辅助功能」中允许 Cleaner，然后重新打开本应用。"
        a.runModal()
        NSApp.terminate(nil)
    }

    fileprivate func scheduleExit() {
        DispatchQueue.main.async { [weak self] in
            self?.exitCleanMode()
        }
    }

    private func exitCleanMode() {
        if let tap = eventTap { CGEvent.tapEnable(tap: tap, enable: false) }
        if let src = runLoopSource { CFRunLoopRemoveSource(CFRunLoopGetCurrent(), src, .commonModes) }
        eventTap = nil
        runLoopSource = nil
        for w in cleanWindows { w.close() }
        cleanWindows.removeAll()
        NSApp.terminate(nil)   // 退出即彻底结束，不驻留后台
    }
}

/// 全屏黑色覆盖层：鼠标移动由 event tap 钳制在四角之外（防触发角）；只有点中中央热区才退出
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

    // 加入父视图后（frame 已确定）再安装追踪区，确保热区范围正确
    override func viewDidMoveToSuperview() {
        super.viewDidMoveToSuperview()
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

// CGEventTap 的 C 回调（不能是捕获闭包，故为顶层函数）
private func eventTapCallback(
    proxy: OpaquePointer,
    type: CGEventType,
    event: CGEvent,
    refcon: UnsafeMutableRawPointer?
) -> Unmanaged<CGEvent>? {
    // 键盘事件（含 Esc、修饰键、媒体键）一律吃掉，实现彻底屏蔽
    if type == .keyDown || type == .keyUp ||
       type == .flagsChanged || type == CGEventType(rawValue: 14)! {
        return nil
    }
    // 鼠标移动：钳制在屏幕四角禁区之外（防触发角），其余区域放行，让用户能移到中央按钮退出
    if type == .mouseMoved {
        var loc = event.location
        let margin: CGFloat = 12
        for screen in NSScreen.screens {
            let f = screen.frame
            guard loc.x >= f.minX, loc.x <= f.maxX, loc.y >= f.minY, loc.y <= f.maxY else { continue }
            if loc.x < f.minX + margin, loc.y < f.minY + margin {
                loc.x = f.minX + margin; loc.y = f.minY + margin
            } else if loc.x > f.maxX - margin, loc.y < f.minY + margin {
                loc.x = f.maxX - margin; loc.y = f.minY + margin
            } else if loc.x < f.minX + margin, loc.y > f.maxY - margin {
                loc.x = f.minX + margin; loc.y = f.maxY - margin
            } else if loc.x > f.maxX - margin, loc.y > f.maxY - margin {
                loc.x = f.maxX - margin; loc.y = f.maxY - margin
            }
            break
        }
        event.location = loc
        return Unmanaged.passRetained(event)
    }
    // 其余事件（如鼠标点击）放行，交给窗口处理「点击退出」
    return Unmanaged.passRetained(event)
}

// MARK: - main
let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
AppDelegate.shared = delegate
app.setActivationPolicy(.regular)
app.run()
