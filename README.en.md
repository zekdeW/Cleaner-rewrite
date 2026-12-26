<div align="center">

# 🧽 Cleaner

**One click into "Clean Mode" — wipe your screen and keyboard worry-free**

English | [简体中文](README.md)

</div>

---

Cleaner is a purely local macOS utility: double-click to launch, every display goes black instantly, the keyboard is fully disabled (even Esc, modifier keys, and media keys do nothing), and the cursor can't reach any hot corner — so you can confidently wipe your screen and keyboard. When you're done, click "Exit" at the center of the screen and the app quits completely, leaving nothing running in the background.

> 🔒 **Privacy promise: no network requests, no telemetry, no third-party dependencies. The entire app is a single Swift file you can build yourself.**

## ✨ Features

- 🖥️ **Full-screen overlay**: black windows cover all displays (menu bar and Dock included) and follow Space switching
- ⌨️ **Complete keyboard lockout**: keyDown / keyUp / modifiers / media keys are all swallowed
- 🖱️ **Hot-corner protection**: mouse movement and dragging are clamped outside a 12px exclusion zone in each corner (works on multi-display setups, including staggered left/right/above/below layouts), so Hot Corners and the screensaver never trigger
- 👆 **Center hotspot exit**: hover over the screen center and the text fades into a button; click it to quit
- 💨 **Quit means quit**: disables the input listener, closes windows, terminates the process — nothing lingers
- 🛡️ **No silent failure**: the event tap is re-enabled automatically if the system disables it; display sleep is blocked during Clean Mode

## 📦 Build

No Xcode project needed — just the command-line tools:

```bash
./build.sh
```

The script cleans old artifacts, compiles `swiftc -O` for both arm64 and x86_64 and merges them into a universal binary with `lipo`, copies `Info.plist`, copies the bundled `Cleaner.icns` icon, then ad-hoc signs the app (failing loudly if signing fails) and removes the quarantine attribute.

Other handy commands:

```bash
# Type-check only (no files modified)
swiftc -typecheck Cleaner.swift

# Re-sign after changes if Gatekeeper complains
codesign --force --sign - Cleaner.app
```

Requirements: macOS 11+ (universal binary for both Apple Silicon and Intel) and Xcode Command Line Tools (the icon is bundled — no Python/Pillow needed).

> ⚠️ The build uses ad-hoc signing: every rebuild changes the signature fingerprint, so macOS may ask you to remove and re-enable Cleaner under **System Settings ▸ Privacy & Security ▸ Accessibility**.

## 🚀 Usage

1. Double-click `Cleaner.app`
2. On first launch you'll be guided to enable Cleaner under **System Settings ▸ Privacy & Security ▸ Accessibility** (required — without it the global keyboard block can't work); closing the guide window quits the app instead of leaving it running in the background
3. Once granted, Clean Mode starts automatically
4. When finished, move the cursor to the center of the screen and click the revealed "Exit" button

## 🏗️ How It Works

Everything lives in a single file, `Cleaner.swift`, using only Cocoa + ApplicationServices / CoreGraphics:

| Module | Implementation |
|---|---|
| Overlay | One borderless black window per `NSScreen` at `.screenSaver` level |
| Keyboard lock | `CGEvent.tapCreate` intercepts at the head of the event stream and drops keyboard/media events |
| Hot-corner guard | The event tap rewrites `mouseMoved` and all drag events, clamping them out of each screen's corner zones in Quartz global coordinates |
| Self-healing tap | Re-enables the event tap immediately on `tapDisabledByTimeout` / `tapDisabledByUserInput` |
| Exit hotspot | `hitTest` only passes clicks in the center region; everything else is swallowed by the overlay |
| Permission | `AXIsProcessTrusted()` checks Accessibility access, polling every 0.5s until granted |

## 📁 Project Layout

```
Cleaner-rewrite/
├── Cleaner.swift             # All logic (~470 lines)
├── Info.plist                # Hand-written bundle config
├── build.sh                  # One-shot build script
├── Cleaner.icns              # App icon (used directly by the build)
├── assets/
│   └── icon_master_1024.png  # 1024px icon master (transparent corners)
├── make_icon.py              # Legacy placeholder-icon generator (deprecated)
└── .gitignore
```

## 📄 License

[MIT](LICENSE)
