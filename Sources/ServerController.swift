import Foundation

/// Spawns and supervises the local `dsh web` server process.
///
/// The server is started with `--port 0` so the OS assigns a free port (this
/// avoids colliding with any existing DeepSeek Harness instance, e.g. one
/// already listening on 3080). The printed URL line
/// (`dsh web: http://127.0.0.1:PORT`) is parsed from stdout, the port is
/// verified with an HTTP probe, and `onReady` fires with the final URL.
final class ServerController {

    enum State {
        case idle, starting, running, stopped
    }

    private(set) var state: State = .idle
    private(set) var serverURL: URL?

    var onReady: ((URL) -> Void)?
    var onExit: ((String) -> Void)?

    private var process: Process?
    private var outputText = ""
    private var stderrTail = ""
    private var readyPolling = false

    // MARK: - Start / stop

    func start(node: URL) {
        guard state == .idle || state == .stopped else { return }
        state = .starting
        serverURL = nil
        outputText = ""
        stderrTail = ""
        readyPolling = false

        // Primary: the runtime bundled inside the app bundle (offline, fast).
        // Fallback: `npx --yes @deepseek-ai/dsh web` next to the resolved node.
        let bundledBin = Bundle.main.resourceURL?
            .appendingPathComponent("runtime/node_modules/@deepseek-ai/dsh/lib/bin.js")
        var args: [String]
        if let bundledBin, FileManager.default.fileExists(atPath: bundledBin.path) {
            args = [bundledBin.path, "web", "--port", "0"]
        } else {
            let npx = node.deletingLastPathComponent().appendingPathComponent("npx")
            guard FileManager.default.isExecutableFile(atPath: npx.path) else {
                state = .stopped
                onExit?("未找到内置运行时，且 \(npx.path) 不可用。")
                return
            }
            args = [npx.path, "--yes", "@deepseek-ai/dsh", "web", "--port", "0"]
        }

        let proc = Process()
        proc.executableURL = node
        proc.arguments = args

        var env = ProcessInfo.processInfo.environment
        if let home = UserDefaults.standard.string(forKey: "DSHHome"), !home.isEmpty {
            env["DSH_HOME"] = home
        }
        proc.environment = env
        proc.currentDirectoryURL = FileManager.default.homeDirectoryForCurrentUser

        let outPipe = Pipe()
        let errPipe = Pipe()
        proc.standardOutput = outPipe
        proc.standardError = errPipe

        outPipe.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            guard !data.isEmpty else {
                handle.readabilityHandler = nil
                return
            }
            self?.consumeOutput(data)
        }
        errPipe.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            guard !data.isEmpty else {
                handle.readabilityHandler = nil
                return
            }
            self?.consumeError(data)
        }

        proc.terminationHandler = { [weak self] _ in
            self?.processDidExit()
        }

        do {
            try proc.run()
            process = proc
            recordPID(proc.processIdentifier)
            log("已启动: \(node.path) \(args.joined(separator: " "))")
        } catch {
            state = .stopped
            onExit?("无法启动服务器进程：\(error.localizedDescription)")
        }
    }

    /// Send SIGTERM (graceful), then SIGKILL if the process lingers.
    func stop() {
        guard let proc = process, proc.isRunning else { return }
        state = .stopped
        readyPolling = false
        let pid = proc.processIdentifier
        clearPID()
        proc.terminate()
        DispatchQueue.global().asyncAfter(deadline: .now() + 2.5) { [weak self] in
            guard let self, let p = self.process, p.processIdentifier == pid, p.isRunning else { return }
            kill(pid, SIGKILL)
            self.log("已强制终止服务器进程 \(pid)")
        }
    }

    // MARK: - Output handling

    private func consumeOutput(_ data: Data) {
        guard let s = String(data: data, encoding: .utf8) else { return }
        outputText += s
        while let r = outputText.range(of: "\n") {
            let line = String(outputText[..<r.lowerBound])
            outputText.removeSubrange(...r.lowerBound)
            handleLine(line)
        }
    }

    private func consumeError(_ data: Data) {
        guard let s = String(data: data, encoding: .utf8) else { return }
        stderrTail += s
        if stderrTail.count > 4000 {
            stderrTail = String(stderrTail.suffix(4000))
        }
        for line in s.split(separator: "\n") {
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty { log("server: \(trimmed)") }
        }
    }

    private func handleLine(_ line: String) {
        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty { log(trimmed) }
        guard state == .starting, !readyPolling else { return }
        if let url = parseURL(from: line) {
            readyPolling = true
            verifyThenReady(url)
        }
    }

    private func parseURL(from line: String) -> URL? {
        guard let range = line.range(of: #"http://127\.0\.0\.1:\d+"#, options: .regularExpression) else {
            return nil
        }
        return URL(string: String(line[range]))
    }

    /// The server may print the URL a moment before it is fully serving;
    /// probe until it answers 200 (or a generous timeout expires).
    private func verifyThenReady(_ url: URL) {
        pollReady(url, attempt: 0)
    }

    private func pollReady(_ url: URL, attempt: Int) {
        guard state == .starting || state == .running else { return }
        if attempt > 120 {
            finishReady(url)
            return
        }
        var request = URLRequest(url: url)
        request.timeoutInterval = 2
        URLSession.shared.dataTask(with: request) { [weak self] _, response, _ in
            guard let self else { return }
            DispatchQueue.main.async {
                if let http = response as? HTTPURLResponse, http.statusCode == 200 {
                    self.finishReady(url)
                } else {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                        self.pollReady(url, attempt: attempt + 1)
                    }
                }
            }
        }.resume()
    }

    private func finishReady(_ url: URL) {
        state = .running
        readyPolling = false
        serverURL = url
        onReady?(url)
    }

    private func processDidExit() {
        process = nil
        let intentional = (state == .stopped)
        state = .stopped
        if !intentional {
            let reason = stderrTail.isEmpty
                ? "服务器进程意外退出。"
                : "服务器进程意外退出：\n\(stderrTail)"
            DispatchQueue.main.async { [weak self] in
                self?.onExit?(reason)
            }
        }
    }

    // MARK: - PID bookkeeping (stale-process reaping)

    private func recordPID(_ pid: Int32) {
        guard let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else { return }
        let dir = base.appendingPathComponent("DeepSeekHarness", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let file = dir.appendingPathComponent("server.pid")
        try? String(pid).write(to: file, atomically: true, encoding: .utf8)
    }

    private func clearPID() {
        guard let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else { return }
        try? FileManager.default.removeItem(at: base.appendingPathComponent("DeepSeekHarness/server.pid"))
    }

    private func log(_ message: String) {
        print("DSH Desktop: \(message)")
        fflush(stdout)
    }
}
