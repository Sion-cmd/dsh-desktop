import AppKit
import ServiceManagement
import WebKit

/// Application delegate: owns the window, the WKWebView surface, and the
/// lifecycle of the local DeepSeek Harness server process.
final class AppDelegate: NSObject, NSApplicationDelegate, WKNavigationDelegate, WKUIDelegate, WKDownloadDelegate {

    private var window: NSWindow!
    private var webView: WKWebView!
    private var overlay: OverlayView!
    private let server = ServerController()

    // MARK: - NSApplicationDelegate

    func applicationDidFinishLaunching(_ notification: Notification) {
        enforceSingleInstance()
        installSignalHandlers()
        buildMenu()
        buildWindow()
        startServer()
    }

    /// External SIGTERM/SIGHUP (e.g. `kill`, logout, terminal close) bypass the
    /// normal NSApplication exit flow; route them through it so the server
    /// child is shut down gracefully in `applicationWillTerminate`.
    private func installSignalHandlers() {
        for sig in [SIGTERM, SIGHUP] {
            signal(sig, SIG_IGN)
            let source = DispatchSource.makeSignalSource(signal: sig, queue: .main)
            source.setEventHandler {
                NSApp.terminate(nil)
            }
            source.resume()
            signalSources.append(source)
        }
    }

    private var signalSources: [DispatchSourceSignal] = []

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }

    func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool {
        true
    }

    func applicationWillTerminate(_ notification: Notification) {
        installer?.cancel()
        server.stop()
    }

    // MARK: - Window

    private func buildWindow() {
        let rect = NSRect(x: 0, y: 0, width: 1280, height: 820)
        window = NSWindow(
            contentRect: rect,
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "DeepSeek Harness"
        window.minSize = NSSize(width: 920, height: 600)
        window.center()
        window.setFrameAutosaveName("DSHMainWindow")

        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        webView = WKWebView(frame: rect, configuration: config)
        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.allowsBackForwardNavigationGestures = true
        window.contentView = webView

        overlay = OverlayView(frame: webView.bounds)
        overlay.autoresizingMask = [.width, .height]
        overlay.onRetry = { [weak self] in self?.startServer() }
        webView.addSubview(overlay)

        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    // MARK: - Server lifecycle

    private func startServer() {
        guard installer == nil else { return } // install in progress
        overlay.showStatus("正在查找 Node.js 运行环境…")

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self else { return }
            self.killStaleServer()

            switch NodeResolver.resolve() {
            case .found(let node, let version):
                self.startServer(with: node, version: version)
            case .missing(let reason):
                self.log("未检测到可用 Node.js：\(reason)")
                DispatchQueue.main.async {
                    self.promptForNodeInstall(reason: reason)
                }
            }
        }
    }

    /// Boot the harness server on a known-good Node binary.
    private func startServer(with node: URL, version: String) {
        log("使用 Node.js \(version) @ \(node.path)")
        DispatchQueue.main.async {
            self.server.onReady = { [weak self] url in self?.handleReady(url) }
            self.server.onExit = { [weak self] reason in self?.handleServerExit(reason) }
            self.overlay.showStatus("正在启动 DeepSeek Harness 服务…")
            self.server.start(node: node)
        }
    }

    // MARK: - Node.js install flow

    private var installer: NodeInstaller?

    /// Ask the user how to proceed when no usable Node.js is available:
    /// auto-install the official binary, open the official download page,
    /// pick an existing one, or cancel.
    private func promptForNodeInstall(reason: String) {
        // Unattended mode (documented debug/CI key): skip the dialog.
        if UserDefaults.standard.bool(forKey: "DSHDesktopAutoInstall") {
            runNodeInstall()
            return
        }

        let alert = NSAlert()
        alert.messageText = "未检测到 Node.js 环境"
        alert.informativeText = """
        DeepSeek Harness 需要 Node.js ≥ 22 才能运行。

        「自动安装」将下载官方 Node.js v\(NodeInstaller.defaultVersion)（约 50MB，下载后自动校验 SHA-256），
        安装到本应用的专属目录中：不需要管理员密码，也不会影响你现有的 Node 环境。

        也可以前往官网自行下载安装（见下方链接），或手动选择一个已有的 Node.js 可执行文件。

        检测详情：\(reason)
        """
        alert.accessoryView = makeOfficialDownloadLinkView()
        alert.addButton(withTitle: "自动安装 Node.js")
        alert.addButton(withTitle: "手动选择…")
        alert.addButton(withTitle: "取消")
        alert.beginSheetModal(for: window) { [weak self] response in
            switch response {
            case .alertFirstButtonReturn:
                self?.runNodeInstall()
            case .alertSecondButtonReturn:
                self?.pickNodeManually()
            default:
                self?.showNodeMissingError()
            }
        }
    }

    /// A compact row showing the official download URL as a clickable link
    /// (opens the default browser). Used as the alert's accessory view.
    private func makeOfficialDownloadLinkView() -> NSView {
        let url = NodeInstaller.officialDownloadPage

        let label = NSTextField(labelWithString: "官方下载页面：")
        label.font = .systemFont(ofSize: 12)
        label.textColor = .secondaryLabelColor

        let linkButton = NSButton(title: "", target: self, action: #selector(openOfficialDownloadPage))
        linkButton.isBordered = false
        linkButton.attributedTitle = NSAttributedString(string: url.absoluteString, attributes: [
            .foregroundColor: NSColor.linkColor,
            .underlineStyle: NSUnderlineStyle.single.rawValue,
            .font: NSFont.systemFont(ofSize: 12),
        ])
        linkButton.setContentHuggingPriority(.defaultLow, for: .horizontal)

        let stack = NSStackView(views: [label, linkButton])
        stack.orientation = .horizontal
        stack.alignment = .centerY
        stack.spacing = 6
        stack.edgeInsets = NSEdgeInsets(top: 6, left: 12, bottom: 6, right: 12)
        stack.frame = NSRect(x: 0, y: 0, width: 400, height: 30)
        return stack
    }

    @objc private func openOfficialDownloadPage() {
        NSWorkspace.shared.open(NodeInstaller.officialDownloadPage)
    }

    private func runNodeInstall() {
        guard installer == nil else { return }
        let installer = NodeInstaller()
        self.installer = installer
        installer.onProgress = { [weak self] _, text in
            DispatchQueue.main.async {
                self?.overlay.showStatus(text)
            }
        }
        overlay.showStatus("正在下载 Node.js v\(NodeInstaller.defaultVersion) …")
        installer.install(version: NodeInstaller.defaultVersion) { [weak self] result in
            guard let self else { return }
            self.installer = nil
            switch result {
            case .success(let r):
                self.log("Node.js 安装成功: \(r.nodeURL.path)")
                self.overlay.showStatus("Node.js 安装成功，正在启动服务…")
                // Use the freshly installed binary directly: a broken explicit
                // override (DSHW_NODE/NodePath) must not loop back into the prompt.
                self.startServer(with: r.nodeURL, version: r.version)
            case .failure(let error):
                self.log("Node.js 安装失败: \(error.localizedDescription)")
                self.overlay.showError("Node.js 安装失败：\n\(error.localizedDescription)\n\n可前往官网手动下载：\(NodeInstaller.officialDownloadPage.absoluteString)")
            }
        }
    }

    private func pickNodeManually() {
        let panel = NSOpenPanel()
        panel.title = "选择 Node.js 可执行文件"
        panel.message = "请选择 Node.js（≥ 22）的 node 可执行文件"
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.prompt = "选择"
        panel.beginSheetModal(for: window) { [weak self] response in
            guard let self else { return }
            if response == .OK, let url = panel.url {
                if let version = NodeResolver.usableVersion(of: url) {
                    UserDefaults.standard.set(url.path, forKey: "NodePath")
                    self.log("已选择 Node.js \(version) @ \(url.path)")
                    self.startServer(with: url, version: version)
                } else {
                    let alert = NSAlert()
                    alert.messageText = "所选文件不是可用的 Node.js"
                    alert.informativeText = "需要版本 ≥ 22 的 Node.js 可执行文件。"
                    alert.addButton(withTitle: "好")
                    alert.beginSheetModal(for: self.window) { [weak self] _ in
                        self?.promptForNodeInstall(reason: "手动选择的文件不可用")
                    }
                }
            } else {
                self.showNodeMissingError()
            }
        }
    }

    private func showNodeMissingError() {
        overlay.showError("未检测到 Node.js（需要 ≥ 22 版本）。\n\n点击「重试」可选择自动安装或手动指定。\n也可以访问 nodejs.org 自行安装后再试。")
    }

    private func handleReady(_ url: URL) {
        log("服务已就绪: \(url.absoluteString)")
        window.title = "DeepSeek Harness — \(url.host ?? "127.0.0.1"):\(url.port ?? 0)"
        overlay.showStatus("正在连接 \(url.absoluteString) …")
        webView.load(URLRequest(url: url))
    }

    private func handleServerExit(_ reason: String) {
        log("服务器意外退出: \(reason)")
        overlay.showError("DeepSeek Harness 服务已停止。\n\n\(reason)")
    }

    // MARK: - Single instance + stale server cleanup

    private func enforceSingleInstance() {
        let me = ProcessInfo.processInfo.processIdentifier
        let myBundle = Bundle.main.bundleIdentifier ?? "ai.deepseek.dsh-desktop"
        for app in NSWorkspace.shared.runningApplications
        where app.bundleIdentifier == myBundle && app.processIdentifier != me {
            app.activate(options: [.activateIgnoringOtherApps])
            NSApp.terminate(nil)
            return
        }
    }

    private func applicationSupportDir() -> URL? {
        guard let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else { return nil }
        let dir = base.appendingPathComponent("DeepSeekHarness", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private var pidFile: URL? {
        applicationSupportDir()?.appendingPathComponent("server.pid")
    }

    /// If a previous session was force-killed, its server process may have
    /// survived; reap the PID we recorded last time before booting a new one.
    private func killStaleServer() {
        guard let file = pidFile,
              let s = try? String(contentsOf: file, encoding: .utf8),
              let pid = Int32(s.trimmingCharacters(in: .whitespacesAndNewlines)),
              pid > 1 else { return }
        if processAlive(pid), isDSHServer(pid) {
            log("清理残留服务器进程 \(pid)")
            kill(pid, SIGTERM)
            for _ in 0..<20 where processAlive(pid) {
                usleep(150_000)
            }
            if processAlive(pid) { kill(pid, SIGKILL) }
        }
        try? FileManager.default.removeItem(at: file)
    }

    private func processAlive(_ pid: Int32) -> Bool {
        kill(pid, 0) == 0
    }

    private func isDSHServer(_ pid: Int32) -> Bool {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/ps")
        p.arguments = ["-p", "\(pid)", "-o", "command="]
        let pipe = Pipe()
        p.standardOutput = pipe
        do { try p.run() } catch { return false }
        p.waitUntilExit()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        return String(data: data, encoding: .utf8)?.contains("bin.js") == true
    }

    // MARK: - Menu

    private func buildMenu() {
        let mainMenu = NSMenu()

        let appItem = NSMenuItem()
        mainMenu.addItem(appItem)
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "关于 DeepSeek Harness", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        appMenu.addItem(.separator())
        let loginItem = NSMenuItem(title: "登录时自动打开 DeepSeek Harness", action: #selector(toggleLaunchAtLogin), keyEquivalent: "")
        loginItem.target = self
        appMenu.addItem(loginItem)
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "隐藏 DeepSeek Harness", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "退出 DeepSeek Harness", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu

        let editItem = NSMenuItem()
        mainMenu.addItem(editItem)
        let editMenu = NSMenu(title: "编辑")
        editMenu.addItem(withTitle: "撤销", action: Selector(("undo:")), keyEquivalent: "z")
        editMenu.addItem(withTitle: "重做", action: Selector(("redo:")), keyEquivalent: "Z")
        editMenu.addItem(.separator())
        editMenu.addItem(withTitle: "剪切", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: "拷贝", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "粘贴", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: "全选", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editItem.submenu = editMenu

        let viewItem = NSMenuItem()
        mainMenu.addItem(viewItem)
        let viewMenu = NSMenu(title: "视图")
        viewMenu.addItem(withTitle: "重新加载", action: #selector(reloadPage), keyEquivalent: "r")
        let openItem = viewMenu.addItem(withTitle: "在浏览器中打开", action: #selector(openInBrowser), keyEquivalent: "o")
        openItem.keyEquivalentModifierMask = [.command, .shift]
        viewMenu.addItem(.separator())
        viewMenu.addItem(withTitle: "后退", action: #selector(goBack), keyEquivalent: "[")
        viewMenu.addItem(withTitle: "前进", action: #selector(goForward), keyEquivalent: "]")
        viewItem.submenu = viewMenu

        let windowItem = NSMenuItem()
        mainMenu.addItem(windowItem)
        let windowMenu = NSMenu(title: "窗口")
        windowMenu.addItem(withTitle: "最小化", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        windowMenu.addItem(withTitle: "缩放", action: #selector(NSWindow.performZoom(_:)), keyEquivalent: "")
        windowItem.submenu = windowMenu
        NSApp.windowsMenu = windowMenu

        NSApp.mainMenu = mainMenu
    }

    @objc private func reloadPage() { webView.reload() }
    @objc private func goBack() { webView.goBack() }
    @objc private func goForward() { webView.goForward() }

    // MARK: - Launch at login (SMAppService, macOS 13+)

    @objc private func toggleLaunchAtLogin() {
        let service = SMAppService.mainApp
        if service.status == .enabled {
            try? service.unregister()
        } else {
            try? service.register()
        }
        log("登录时自动打开: \(SMAppService.mainApp.status == .enabled ? "开" : "关")")
    }

    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        if menuItem.action == #selector(toggleLaunchAtLogin) {
            menuItem.state = SMAppService.mainApp.status == .enabled ? .on : .off
        }
        return true
    }

    @objc private func openInBrowser() {
        if let url = webView.url ?? server.serverURL {
            NSWorkspace.shared.open(url)
        }
    }

    // MARK: - WKNavigationDelegate

    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        log("开始加载: \(webView.url?.absoluteString ?? "?")")
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        log("页面加载完成: \(webView.url?.absoluteString ?? "?")")
        overlay.hide()
        window.makeFirstResponder(webView)
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        guard (error as NSError).code != NSURLErrorCancelled else { return }
        log("页面加载失败: \(error.localizedDescription)")
        overlay.showError("无法加载页面：\(error.localizedDescription)")
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        guard (error as NSError).code != NSURLErrorCancelled else { return }
        log("页面导航失败: \(error.localizedDescription)")
        overlay.showError("页面出错：\(error.localizedDescription)")
    }

    // MARK: - WKUIDelegate

    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if navigationAction.targetFrame == nil, let url = navigationAction.request.url {
            NSWorkspace.shared.open(url)
        }
        return nil
    }

    func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping () -> Void) {
        let alert = NSAlert()
        alert.messageText = message
        alert.beginSheetModal(for: window) { _ in completionHandler() }
    }

    func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping (Bool) -> Void) {
        let alert = NSAlert()
        alert.messageText = message
        alert.addButton(withTitle: "确定")
        alert.addButton(withTitle: "取消")
        alert.beginSheetModal(for: window) { resp in
            completionHandler(resp == .alertFirstButtonReturn)
        }
    }

    func webView(_ webView: WKWebView, runJavaScriptTextInputPanelWithPrompt prompt: String,
                 defaultText: String?, initiatedByFrame frame: WKFrameInfo,
                 completionHandler: @escaping (String?) -> Void) {
        let alert = NSAlert()
        alert.messageText = prompt
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 260, height: 24))
        field.stringValue = defaultText ?? ""
        alert.accessoryView = field
        alert.addButton(withTitle: "确定")
        alert.addButton(withTitle: "取消")
        alert.beginSheetModal(for: window) { resp in
            completionHandler(resp == .alertFirstButtonReturn ? field.stringValue : nil)
        }
    }

    // MARK: - Downloads

    func webView(_ webView: WKWebView, navigationAction: WKNavigationAction, didBecome download: WKDownload) {
        download.delegate = self
    }

    func download(_ download: WKDownload, decideDestinationUsing response: URLResponse,
                  suggestedFilename: String, completionHandler: @escaping (URL?) -> Void) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = suggestedFilename
        if let downloads = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first {
            panel.directoryURL = downloads
        }
        panel.beginSheetModal(for: window) { resp in
            completionHandler(resp == .OK ? panel.url : nil)
        }
    }

    func downloadDidFinish(_ download: WKDownload) {
        log("下载完成: \(download.originalRequest?.url?.lastPathComponent ?? "")")
    }

    func download(_ download: WKDownload, didFailWithError error: Error, resumeData: Data?) {
        log("下载失败: \(error.localizedDescription)")
    }

    // MARK: - Logging

    private func log(_ message: String) {
        print("DSH Desktop: \(message)")
        fflush(stdout)
    }
}
