# DeepSeek Harness 桌面端（macOS）

[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](LICENSE)
[![Platform](https://img.shields.io/badge/platform-macOS%2013%2B-blue.svg)]()
[![Swift](https://img.shields.io/badge/Swift-6-orange.svg)]()
[![Arch](https://img.shields.io/badge/arch-arm64%20%7C%20x86_64-lightgrey.svg)]()

[English](README.md) | [中文](README.zh-CN.md)

> ⚠️ **社区项目，非官方出品。** DeepSeek Harness 本体、`@deepseek-ai/*` 软件包与官方前端版权归 [deepseek-ai](https://github.com/deepseek-ai) 及其贡献者所有（MIT 许可）。本应用是对官方 `dsh web` 服务器的独立包装，**与 DeepSeek 无官方隶属或背书关系**。上游项目目前处于**公测阶段（v0.1.0-rc.6）**，本构建捆绑该版本——升级方式见下文「从源码构建」。

一个原生 macOS 应用：一键启动 [DeepSeek Harness](https://github.com/deepseek-ai/deepseek-harness) 的浏览器界面，体验类似 Codex 桌面端。
打开应用 → 自动检测 Node.js 环境 → 在应用窗口内嵌显示前端界面 → 退出应用时自动关闭服务。

**无需终端、无需手动启动服务。**

## ✨ 功能特性

- **一键桌面体验**：原生窗口（WKWebView）内嵌 DeepSeek Harness 界面，像普通应用一样从 Dock 启动。
- **零配置环境检测**：自动在 nvm / Homebrew / Volta / fnm / 登录 shell 中查找可用的 Node.js（≥ 22）——即使 GUI 应用从 Finder 启动时没有 shell PATH。
- **引导式 Node.js 安装**：Node.js 缺失或版本过低时弹出确认对话框：
  - 展示**可点击的官网下载链接**（点击直接跳转 nodejs.org）；
  - 一键**自动安装**：下载官方预编译包（约 50MB）、对照 `SHASUMS256.txt` 校验 SHA-256 后安装到应用专属目录——**无需管理员密码、不污染系统环境**；
  - 或**手动选择**已有的 node 可执行文件（自动记住选择）。
- **自包含运行时**：`@deepseek-ai/dsh` 及其依赖打包进应用（`Contents/Resources/runtime`），启动快、断网可用；仅在内置包缺失时回退 npx。
- **零端口冲突**：服务以 `--port 0` 绑定 `127.0.0.1` 的随机空闲端口，URL 从服务端 stdout 解析并经 HTTP 探测确认后才加载界面。
- **干净的生命周期**：退出应用（⌘Q / 关窗 / 甚至 kill / 注销）都会优雅关闭服务（SIGTERM，超时 SIGKILL）；强杀残留的服务进程会在下次启动时通过 PID 文件自动清理。
- **单实例运行**：重复启动只聚焦已有窗口。
- **数据共享**：与命令行共用 `~/.dsh`，历史会话、凭据、设置全部沿用。
- **通用二进制**：arm64 + x86_64，macOS 13+。
- **桌面细节**：完整编辑菜单（WebView 内复制粘贴可用）、会话日志下载（保存面板）、⌘R 刷新、⇧⌘O 在浏览器中打开、**登录时自动打开**（应用菜单开关，SMAppService）。
- **透明可审计**：应用内置 `runtime-manifest.txt`（每个 npm 包 `name@version` 清单，便于供应链审计）；DMG 为自动生成的装修布局（背景图 + 拖入提示）。

## 🧠 工作原理

```
┌─────────────────────────── DeepSeek Harness.app ───────────────────────────┐
│  Swift/AppKit + WKWebView 窗口                                             │
│      │                                                                     │
│      │ 1. 检测 Node.js (≥22)：nvm / Homebrew / volta / 登录 shell          │
│      │    ├─ 找到 → 直接使用                                               │
│      │    └─ 缺失 → 弹窗确认（含可点击的官网下载链接）：                   │
│      │         「自动安装」/「官网自行下载」/「手动选择」/「取消」           │
│      │         自动安装：下载官方 Node.js（SHA-256 校验）到应用专属目录     │
│      │        ~/Library/Application Support/DeepSeekHarness/node/          │
│      │        （无需管理员密码，不影响现有 Node 环境）                     │
│      │ 2. 启动子进程：node <内置运行时>/bin.js web --port 0                 │
│      │    （内置 @deepseek-ai/dsh，离线可用；找不到时回退 npx）             │
│      │ 3. 解析 stdout 中的 dsh web: http://127.0.0.1:PORT                   │
│      │ 4. HTTP 探测确认 200 后，WKWebView 加载该地址                        │
│      │ 5. 退出应用 → SIGTERM 关闭服务（2.5s 后仍存活则 SIGKILL）            │
│      └──────────────┬───────────────────────────────▲──────────────────────┘
│              spawn / stdout                加载 http://127.0.0.1:PORT       │
│                     ▼                                                    │
│        node …/dsh/lib/bin.js web --port 0                                  │
│        （监听 127.0.0.1 的随机空闲端口，写入 ~/.dsh）                        │
└────────────────────────────────────────────────────────────────────────────┘
```

## 📸 截图

*（在这里补充你的截图，例如主窗口、Node.js 安装引导弹窗等。）*

## 📦 安装

从 [Releases](https://github.com/Sion-cmd/dsh-desktop/releases) 下载最新的 `DeepSeek-Harness-<版本>.dmg`，打开后把 **DeepSeek Harness** 拖入 Applications（或直接从 DMG 运行）。

> DMG 约 30MB（LZFSE 压缩 + 装修布局）。`@deepseek-ai/dsh` 运行时被打包进应用以支持离线使用；构建时会自动精简（剔除源码地图、类型声明、文档、测试及非 macOS 平台二进制），设置 `DSH_NO_PRUNE=1` 可保留完整依赖树。

### 系统要求

- macOS 13 及以上（Apple Silicon 或 Intel）
- Node.js 为**可选**：已有 Node ≥ 22（nvm / Homebrew / Volta 等）会自动使用；没有则一键自动安装。

### ⚠️ 首次打开提示"Apple 无法验证应用"（Gatekeeper）

发布包为 **ad-hoc 签名、未做 Apple 公证**（无 Apple Developer ID），首次打开时 macOS 可能显示：

> **"Apple 无法验证"DeepSeek Harness"是否包含可能危害 Mac 安全或泄漏隐私的恶意软件。"**

**这是正常且安全的提示**——macOS 对任何从网上下载且未经 Apple 公证的应用都会显示这条警告，并非检测到病毒。本应用由本仓库的开源代码构建，不含恶意软件。只需放行**一次**，以下三种方法任选其一：

| 方法 | 难度 | 适用场景 |
|---|---|---|
| **方法 1：右键 → 打开** | ⭐ 最简单 | 大多数用户 |
| **方法 2：系统设置放行** | ⭐⭐ | 无法右键打开时 |
| **方法 3：终端命令** | ⭐⭐⭐ | 高级用户 / 批量部署 |

#### 方法 1：右键 → 打开（最快）

1. 打开「访达」→「应用程序」
2. **右键**（或按住 Control 点击）「DeepSeek Harness」
3. 在菜单中选择「**打开**」
4. 弹出的对话框中再点「**打开**」
5. 完成——之后正常双击即可启动

#### 方法 2：系统设置里放行

1. 打开「系统设置」（苹果菜单 → 系统设置…）
2. 进入「**隐私与安全性**」
3. 向下滚动到「**安全性**」区域
4. 找到 *"DeepSeek Harness" 已被阻止使用* 的提示，点击「**仍要打开**」（如提示请先点击锁头 🔒 并输入密码）
5. 在确认对话框中点「打开」

#### 方法 3：终端清除隔离标记

打开「终端」执行：

```bash
xattr -dr com.apple.quarantine "/Applications/DeepSeek Harness.app"
```

然后正常双击打开即可。

---

**为什么会这样？** macOS 会把所有从网上下载的应用标记为"隔离"状态，在没有 Apple 公证票据的情况下拦截首次启动。这个警告**不是病毒检测结果**。你可以通过从源码自行构建（`./build.sh`）来验证应用的安全性。如需让所有用户免于警告，请使用 Apple Developer ID 签名并公证——参见下文「签名与分发」。

## 🚀 使用

1. 启动 **DeepSeek Harness**。
2. 本地服务就绪后（约几秒），窗口即显示 Harness 界面。
3. 关闭窗口或 ⌘Q 退出，服务随应用一起关闭。

菜单：`视图 → 在浏览器中打开`（⇧⌘O）可切到默认浏览器；`重新加载`（⌘R）。

## ⚙️ 高级选项

| 选项 | 说明 |
|---|---|
| `DSHW_NODE=/path/to/node` 环境变量 | 强制使用指定 Node；若不可用则视为缺失并弹出安装引导 |
| `defaults write ai.deepseek.dsh-desktop NodePath "/path/to/node"` | 持久化手动选择的 Node |
| `defaults write ai.deepseek.dsh-desktop DSHDesktopAutoInstall -bool true` | 无人值守模式：检测缺失时跳过弹窗直接自动安装 |
| `DeepSeekHarness --install-node-headless [version]` | 命令行静默安装 Node 到应用目录（输出 `NODE_INSTALL_OK/FAIL`），可用于脚本化部署 |
| `defaults write ai.deepseek.dsh-desktop DSHHome "/path/to/dsh-home"` | 更换 DSH_HOME |

## 🔨 从源码构建

依赖：Xcode Command Line Tools（swiftc / codesign / hdiutil）、npm。

```bash
git clone https://github.com/Sion-cmd/dsh-desktop.git
cd <仓库目录>
./build.sh
# 产物：
#   DeepSeek-Harness-1.3.0.dmg
#   build/Staging/DeepSeek Harness.app
```

`build.sh` 会优先复用本机已有的 `@deepseek-ai/dsh` npx 缓存（快、离线），否则从 npm registry 安装进应用包；最后用 `hdiutil` 生成 DMG。

**升级内置运行时**：上游仍处于公测、发版频繁。要重新捆绑新版 `@deepseek-ai/dsh`，只需修改 `build.sh` 顶部的 `PKG_VERSION`（如 `PKG_VERSION="@deepseek-ai/dsh@0.2.0"`）后重新执行 `./build.sh`——应用本体无需任何改动。

### 目录结构

```
Sources/            Swift 应用壳（AppKit + WKWebView）
  main.swift        入口（含 --install-node-headless 静默安装模式）
  AppDelegate.swift 窗口/菜单/生命周期/安装引导
  ServerController.swift  服务子进程管理
  NodeResolver.swift       Node.js 查找与检测
  NodeInstaller.swift      Node.js 下载/校验/安装
  OverlayView.swift       启动/错误界面
Tools/make-icon.swift     图标生成
Info.plist          应用配置
build.sh            一键构建脚本
```

## 🩺 常见问题

| 现象 | 处理 |
|---|---|
| 弹出"未检测到 Node.js 环境" | 点「自动安装」一键解决；或点击弹窗中的官网链接自行下载；或「手动选择」指定已有 Node；或取消后自行安装再点"重试" |
| 提示"服务器进程意外退出" | 点"重试"；若反复失败，从终端运行 `dsh web` 查看具体报错 |
| 端口冲突 | 不会发生：每次启动使用系统分配的空闲端口 |
| WebView 内无法粘贴 | 使用编辑菜单（⌘V），这是 macOS 的标准行为 |
| 残留的旧服务进程 | 下次启动时自动清理（PID 文件） |

## 🔒 安全说明

- 服务仅监听 **127.0.0.1** 的随机空闲端口，与 `dsh web` 完全一致。
- 下载的 Node.js 在安装前会对照官方 `SHASUMS256.txt` 校验。
- Node.js 安装在应用专属目录——无需管理员权限，不修改系统路径。
- 所有数据仍保存在你原有的 `~/.dsh` 中。
- 应用以 **hardened runtime** 标志构建；发布包为 ad-hoc 签名。

## 📦 签名与分发

本地构建为 ad-hoc 签名，其他机器可能提示 Gatekeeper 警告（右键 → 打开）。要免警告分发，需要 Apple Developer 账号：

```bash
DEVELOPER_ID="Developer ID Application: Your Name (TEAMID)" \
./sign-and-notarize.sh build/Staging/DeepSeek\ Harness.app
```

脚本会用 hardened runtime + 时间戳签名、通过 `notarytool` 提交 Apple 公证服务（使用 `APPLE_ID`/`APPLE_TEAM_ID`/`APPLE_APP_PASSWORD` 环境变量或已保存的 keychain profile），并装订票据。之后重新打包 DMG 即可。

推送 `v*` tag 时，[GitHub Actions](.github/workflows/build.yml) 会自动构建 DMG 并发布到 Releases。

## 📄 许可证

[MIT](LICENSE) © 2026 DeepSeek Harness Desktop contributors。

DeepSeek Harness 是 DeepSeek 的产品。本项目是其开源 CLI 的社区封装，**与 DeepSeek 无官方隶属或背书关系**。
