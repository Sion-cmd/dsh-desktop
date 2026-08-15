# DeepSeek Harness Desktop

[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](LICENSE)
[![Platform](https://img.shields.io/badge/platform-macOS%2013%2B-blue.svg)]()
[![Swift](https://img.shields.io/badge/Swift-6-orange.svg)]()
[![Arch](https://img.shields.io/badge/arch-arm64%20%7C%20x86_64-lightgrey.svg)]()

[English](README.md) | [中文](README.zh-CN.md)

> ⚠️ **Community project — not an official release.** DeepSeek Harness itself,
> the `@deepseek-ai/*` packages and the official frontend are the property of
> [deepseek-ai](https://github.com/deepseek-ai) and its contributors (MIT
> licensed). This app is an independent wrapper around the official `dsh web`
> server and is **not affiliated with or endorsed by DeepSeek**. The upstream
> project is in **public beta (v0.1.0-rc.6)**; this build bundles that version —
> see [Upgrading the bundled runtime](#-building-from-source) to rebundle newer
> releases.

A native **macOS desktop shell** for the [DeepSeek Harness](https://github.com/deepseek-ai/deepseek-harness) browser UI — a Codex-style desktop experience: one click from the Dock, and the app starts the local `dsh web` server in the background, embeds the UI in a native window, and shuts the server down cleanly when you quit.

**No terminal, no `npx` dance, no manual server juggling.**

## ✨ Features

- **One-click desktop experience** — native window (WKWebView) embedding the DeepSeek Harness UI; open it from the Dock like any other app.
- **Zero-config environment handling** — automatically locates a usable Node.js (≥ 22) across nvm / Homebrew / Volta / fnm / login shells, even though GUI apps launched from Finder have no shell `PATH`.
- **Guided Node.js installation** — when Node.js is missing or too old, a confirmation dialog appears with:
  - a **clickable link to the official download page** (jumps straight to nodejs.org),
  - one-click **auto-install**: downloads the official prebuilt binary (~50 MB), verifies it against `SHASUMS256.txt`, and installs it into the app's own support directory — **no admin password, no system pollution**,
  - or **manual pick** of an existing `node` binary (remembered for next time).
- **Self-contained runtime** — the `@deepseek-ai/dsh` CLI and its dependencies are bundled inside the app (`Contents/Resources/runtime`), so it starts fast and works offline; falls back to `npx` only if the bundle is missing.
- **Zero port conflicts** — the server binds `127.0.0.1` on an OS-assigned free port (`--port 0`); the URL is parsed from the server's stdout and verified with an HTTP probe before the UI loads.
- **Clean lifecycle** — quitting the app (Cmd+Q, window close, or even `kill`/logout) shuts the server down gracefully (SIGTERM, SIGKILL fallback). Orphaned servers from force-quits are reaped automatically on the next launch via a PID file.
- **Single instance** — launching the app again just focuses the existing window.
- **Shared state** — uses the same `~/.dsh` as the CLI, so your sessions, credentials and settings carry over.
- **Universal binary** — arm64 + x86_64, macOS 13+.
- **Desktop niceties** — full Edit menu (copy/paste works in the WebView), session-log downloads via a save panel, ⌘R reload, ⇧⌘O open-in-browser, **launch at login** (app menu toggle, SMAppService).
- **Transparent by design** — the app ships a `runtime-manifest.txt` listing every bundled npm package (`name@version`) for supply-chain auditing; the DMG gets a styled layout (background + drag-to-Applications hint) generated automatically.

## 🧠 How it works

```
┌────────────────────────── DeepSeek Harness.app ──────────────────────────┐
│  Swift / AppKit + WKWebView window                                      │
│      │                                                                  │
│      │ 1. Detect Node.js (≥22): nvm / Homebrew / Volta / login shell    │
│      │    ├─ found    → use it                                          │
│      │    └─ missing  → confirmation dialog with a clickable official   │
│      │                  download link; options: auto-install / open     │
│      │                  site / pick a node binary / cancel              │
│      │                  (auto-install: official binary, SHA-256         │
│      │                   verified, installed under the app's support    │
│      │                   directory — no admin password)                 │
│      │ 2. Spawn: node <bundled runtime>/bin.js web --port 0             │
│      │ 3. Parse "dsh web: http://127.0.0.1:PORT" from stdout            │
│      │ 4. Probe HTTP 200, then load the URL in WKWebView                │
│      │ 5. Quit → SIGTERM the server (SIGKILL after 2.5s if needed)      │
│      └───────────────┬───────────────────────────────▲──────────────────┘
│              spawn / stdout                  load http://127.0.0.1:PORT  │
│                      ▼                                                 │
│        node …/@deepseek-ai/dsh/lib/bin.js web --port 0                  │
│        (listens on 127.0.0.1, writes to ~/.dsh — same as `dsh web`)     │
└──────────────────────────────────────────────────────────────────────────┘
```

## 📸 Screenshots

*(Add your screenshots here — e.g. the main window, the Node.js install dialog.)*

## 📦 Installation

Download the latest `DeepSeek-Harness-<version>.dmg` from [Releases](https://github.com/Sion-cmd/dsh-desktop/releases), open it and drag **DeepSeek Harness** into Applications — or run it straight from the DMG.

> The DMG is ~30 MB (LZFSE-compressed, styled layout). The `@deepseek-ai/dsh` runtime is bundled inside the app so it works offline; at build time it is pruned (source maps, type declarations, docs, tests and non-macOS binaries are stripped) — set `DSH_NO_PRUNE=1` to keep the full tree.

### Requirements

- macOS 13 or later (Apple Silicon or Intel)
- Node.js is **optional**: an existing Node.js ≥ 22 (nvm, Homebrew, Volta, …) is used automatically; if none is found, the app installs one for you with one click.

### ⚠️ First launch: "Apple cannot verify..." (Gatekeeper)

Releases are **ad-hoc signed and not notarized** (no Apple Developer ID), so the first time you open the app, macOS may show:

> **"Apple cannot verify 'DeepSeek Harness' is free of malware that may harm your Mac or leak your privacy."**

**This is normal and safe** — it is the standard warning macOS shows for *any* app downloaded from the internet that has not been notarized by Apple. The app is built from the open source code in this repository; it contains no malware. You only need to allow it **once** — pick any of the three methods below:

| Method | Difficulty | Best for |
|---|---|---|
| **1. Right-click → Open** | ⭐ Easiest | Most users |
| **2. Allow in System Settings** | ⭐⭐ | When method 1 isn't available |
| **3. Terminal command** | ⭐⭐⭐ | Advanced users / fleet deployment |

#### Method 1: Right-click → Open (fastest)

1. Open **Finder** → **Applications**
2. **Right-click** (or Control-click) on **DeepSeek Harness**
3. Choose **Open** from the context menu
4. In the dialog that appears, click **Open** again
5. Done — from now on, double-click to launch as usual

#### Method 2: Allow in System Settings

1. Open **System Settings** (Apple menu → System Settings…)
2. Go to **Privacy & Security**
3. Scroll down to the **Security** section
4. Find the message *"DeepSeek Harness was blocked from use"* and click **Open Anyway** (if prompted, click the lock 🔒 and enter your password first)
5. Click **Open** in the confirmation dialog

#### Method 3: Remove the quarantine flag (Terminal)

Open **Terminal** and run:

```bash
xattr -dr com.apple.quarantine "/Applications/DeepSeek Harness.app"
```

Then double-click the app normally.

---

**Why does this happen?** macOS marks every app downloaded from the internet as "quarantined" and, without an Apple notarization ticket, blocks its first launch. The warning is *not* a virus detection. You can verify the app is safe by building it yourself from source (`./build.sh`). For a warning-free experience for all users, sign with an Apple Developer ID and notarize — see [Signing & distribution](#-signing--distribution).

## 🚀 Usage

1. Launch **DeepSeek Harness**.
2. The window shows the Harness UI once the local server is ready (a few seconds).
3. Quit by closing the window or Cmd+Q — the server shuts down with the app.

Menu: **View → Open in Browser** (⇧⌘O) to switch to your default browser; **Reload** (⌘R).

## ⚙️ Advanced configuration

| Option | Description |
|---|---|
| `DSHW_NODE=/path/to/node` (env) | Force a specific Node.js; if unusable, treated as missing → install prompt |
| `defaults write ai.deepseek.dsh-desktop NodePath "/path/to/node"` | Persist a manually picked Node.js |
| `defaults write ai.deepseek.dsh-desktop DSHDesktopAutoInstall -bool true` | Unattended mode: skip the dialog and auto-install |
| `DeepSeekHarness --install-node-headless [version]` | Headless Node.js install into the app support dir (prints `NODE_INSTALL_OK`/`FAIL`) — handy for scripting |
| `defaults write ai.deepseek.dsh-desktop DSHHome "/path/to/dsh-home"` | Override `DSH_HOME` |

## 🔨 Building from source

Prerequisites: Xcode Command Line Tools (`swiftc`, `codesign`, `hdiutil`) and npm.

```bash
git clone https://github.com/Sion-cmd/dsh-desktop.git
cd <repo>
./build.sh
# Outputs:
#   DeepSeek-Harness-1.3.0.dmg
#   build/Staging/DeepSeek Harness.app
```

`build.sh` reuses an existing local npx cache of `@deepseek-ai/dsh` when present (fast, offline), otherwise installs it from the npm registry into the bundle. The final step produces the DMG with `hdiutil`.

**Upgrading the bundled runtime**: upstream is still in beta and ships new versions
frequently. To rebundle a newer `@deepseek-ai/dsh`, change `PKG_VERSION` at the top of
`build.sh` (e.g. `PKG_VERSION="@deepseek-ai/dsh@0.2.0"`) and run `./build.sh` again —
nothing else in the app needs to change.

### Project structure

```
Sources/                Swift app shell (AppKit + WKWebView)
  main.swift            Entry point (incl. --install-node-headless mode)
  AppDelegate.swift     Window / menus / lifecycle / install guidance
  ServerController.swift  Server child-process management
  NodeResolver.swift    Node.js detection
  NodeInstaller.swift   Node.js download / verify / install
  OverlayView.swift     Startup & error UI
Tools/make-icon.swift   Icon generator
Info.plist              App configuration
build.sh                One-shot build script
```

## 🩺 Troubleshooting

| Symptom | Fix |
|---|---|
| “Node.js environment not detected” dialog | Click **Auto-install** (one click); or click the official-site link and install it yourself; or **Choose…** an existing `node` binary; or install one yourself and hit **Retry** |
| “Server exited unexpectedly” | Hit **Retry**; if it keeps failing, run `dsh web` from a terminal to see the real error |
| Port conflicts | Impossible by design: every launch uses an OS-assigned free port |
| Paste doesn't work in the WebView | Use the Edit menu (⌘V) — standard macOS behavior |
| Old orphaned server processes | Auto-reaped on next launch (PID file) |

## 🔒 Security notes

- The server listens on **127.0.0.1 only**, on a random free port — exactly like `dsh web`.
- The downloaded Node.js is verified against the official `SHASUMS256.txt` before installation.
- Node.js is installed into the app's own support directory — no admin rights, no changes to system paths.
- All data stays in your existing `~/.dsh`.
- The app is built with the **hardened runtime** flag; releases are ad-hoc signed.

## 📦 Signing & distribution

Local builds are ad-hoc signed, so other machines may show a Gatekeeper warning (right-click → Open). To distribute without warnings you need an Apple Developer account:

```bash
DEVELOPER_ID="Developer ID Application: Your Name (TEAMID)" \
./sign-and-notarize.sh build/Staging/DeepSeek\ Harness.app
```

The script signs with hardened runtime + timestamp, submits to Apple's notary service (via `notarytool`, using `APPLE_ID`/`APPLE_TEAM_ID`/`APPLE_APP_PASSWORD` env vars or a saved keychain profile), and staples the ticket. Then repackage the DMG (`DSH_PLAIN_DMG=1 ./build.sh` after copying the signed app back, or run `build.sh` with the signed app in place).

Tag pushes (`v*`) build the DMG automatically via [GitHub Actions](.github/workflows/build.yml) and attach it to a Release.

## 📄 License

[MIT](LICENSE) © 2026 DeepSeek Harness Desktop contributors.

DeepSeek Harness is a product of DeepSeek. This project is a community wrapper around its open-source CLI and is **not** officially affiliated with or endorsed by DeepSeek.
