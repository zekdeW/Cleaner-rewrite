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
- 🖱️ **Hot-corner protection**: mouse movement is clamped outside a 12px exclusion zone in each corner, so Hot Corners and the screensaver never trigger
- 👆 **Center hotspot exit**: hover over the screen center and the text fades into a button; click it to quit
- 💨 **Quit means quit**: disables the input listener, closes windows, terminates the process — nothing lingers

## 📦 Build

No Xcode project needed — just the command-line tools:

```bash
./build.sh
```

The script compiles with `swiftc -O`, copies `Info.plist`, generates the icon with Python (requires Pillow), then ad-hoc signs the app and removes the quarantine attribute.

Other handy commands:

```bash
# Type-check only (no files modified)
swiftc -typecheck Cleaner.swift

# Re-sign after changes if Gatekeeper complains
codesign --force --deep --sign - Cleaner.app
```

Requirements: macOS 10.15+, Xcode Command Line Tools, Python 3 + Pillow + numpy (icon generation only), `iconutil` (ships with macOS).

## 🚀 Usage

1. Double-click `Cleaner.app`
2. On first launch you'll be guided to enable Cleaner under **System Settings ▸ Privacy & Security ▸ Accessibility** (required — without it the global keyboard block can't work)
3. Once granted, Clean Mode starts automatically
4. When finished, move the cursor to the center of the screen and click the revealed "Exit" button

## 🏗️ How It Works

Everything lives in a single file, `Cleaner.swift`, using only Cocoa + ApplicationServices / CoreGraphics:

| Module | Implementation |
|---|---|
| Overlay | One borderless black window per `NSScreen` at `.screenSaver` level |
| Keyboard lock | `CGEvent.tapCreate` intercepts at the head of the event stream and drops keyboard/media events |
| Hot-corner guard | The event tap rewrites `mouseMoved` coordinates, clamping them out of corner zones |
| Exit hotspot | `hitTest` only passes clicks in the center region; everything else is swallowed by the overlay |
| Permission | `AXIsProcessTrusted()` checks Accessibility access, polling every 0.5s until granted |

## 📁 Project Layout

```
Cleaner-rewrite/
├── Cleaner.swift      # All logic (~320 lines)
├── Info.plist         # Hand-written bundle config
├── build.sh           # One-shot build script
├── make_icon.py       # Icon generation (Pillow)
└── .gitignore
```

## 📄 License

[MIT](LICENSE)
