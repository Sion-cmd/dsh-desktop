import Foundation

/// Locates a usable Node.js runtime (>= 22, which DeepSeek Harness needs).
///
/// GUI apps launched from Finder do not inherit the shell PATH, so we search
/// the well-known install locations explicitly, then the app-managed Node
/// (installed by `NodeInstaller`), then fall back to asking a login shell.
///
/// Explicit overrides (`DSHW_NODE` env or the `NodePath` user default) are
/// authoritative: when one is set but unusable, resolution fails with that
/// detail instead of silently falling through — the caller then offers to
/// install or re-pick.
enum NodeResolver {

    enum Resolution {
        case found(url: URL, version: String)
        case missing(reason: String)
    }

    static func resolve() -> Resolution {
        // 1. Explicit override: DSHW_NODE environment variable.
        if let env = ProcessInfo.processInfo.environment["DSHW_NODE"], !env.isEmpty {
            let url = URL(fileURLWithPath: env)
            if let version = usableVersion(of: url) {
                return .found(url: url, version: version)
            }
            return .missing(reason: "环境变量 DSHW_NODE 指向的 Node.js 不可用（\(env)）")
        }

        // 2. Explicit override: NodePath user default (manual pick).
        if let path = UserDefaults.standard.string(forKey: "NodePath"), !path.isEmpty {
            let url = URL(fileURLWithPath: path)
            if let version = usableVersion(of: url) {
                return .found(url: url, version: version)
            }
            return .missing(reason: "之前手动选择的 Node.js 已不可用（\(path)）")
        }

        // 3. Well-known install locations (nvm / Homebrew / ...).
        var foundAny: (url: URL, version: String)?
        for candidate in systemCandidates() {
            if let version = usableVersion(of: candidate) {
                return .found(url: candidate, version: version)
            }
            if foundAny == nil, let version = anyVersion(of: candidate) {
                foundAny = (candidate, version)
            }
        }

        // 4. Node installed by this app into its support directory.
        for candidate in appManagedCandidates() {
            if let version = usableVersion(of: candidate) {
                return .found(url: candidate, version: version)
            }
            if foundAny == nil, let version = anyVersion(of: candidate) {
                foundAny = (candidate, version)
            }
        }

        // 5. Login shell (covers custom installs).
        if let (url, version) = viaLoginShell(), usableVersion(of: url) != nil {
            return .found(url: url, version: version)
        }

        if let foundAny {
            return .missing(reason: "检测到 Node.js \(foundAny.version)（\(foundAny.url.path)），但版本过低（需要 ≥ 22）")
        }
        return .missing(reason: "常见安装位置与登录 shell 中均未找到 Node.js")
    }

    /// True when `url` is an executable that reports a version >= 22.
    static func usableVersion(of url: URL) -> String? {
        guard FileManager.default.isExecutableFile(atPath: url.path),
              let version = version(of: url),
              major(version) >= 22 else { return nil }
        return version
    }

    /// Version string of any runnable node binary (any version), or nil.
    static func anyVersion(of url: URL) -> String? {
        guard FileManager.default.isExecutableFile(atPath: url.path) else { return nil }
        return version(of: url)
    }

    static func version(of node: URL) -> String? {
        runString([node.path, "--version"])?
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func major(_ version: String) -> Int {
        let s = version.hasPrefix("v") ? String(version.dropFirst()) : version
        return Int(s.split(separator: ".").first ?? "") ?? 0
    }

    /// Node binaries previously installed into this app's support directory
    /// (by `NodeInstaller`), newest first.
    static func appManagedCandidates() -> [URL] {
        guard let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else {
            return []
        }
        let root = base.appendingPathComponent("DeepSeekHarness/node", isDirectory: true)
        guard let entries = try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil) else {
            return []
        }
        return entries
            .filter { $0.lastPathComponent.hasPrefix("v") }
            .sorted { $0.lastPathComponent.compare($1.lastPathComponent, options: [.numeric]) == .orderedDescending }
            .map { $0.appendingPathComponent("bin/node") }
    }

    private static func systemCandidates() -> [URL] {
        var list: [URL] = []
        let home = FileManager.default.homeDirectoryForCurrentUser

        list += [
            URL(fileURLWithPath: "/opt/homebrew/bin/node"),
            URL(fileURLWithPath: "/usr/local/bin/node"),
            URL(fileURLWithPath: "/opt/local/bin/node"),
        ]

        // nvm: ~/.nvm/versions/node/vX.Y.Z/bin/node (newest first)
        let nvmRoot = home.appendingPathComponent(".nvm/versions/node")
        if let entries = try? FileManager.default.contentsOfDirectory(at: nvmRoot, includingPropertiesForKeys: nil) {
            let dirs = entries
                .filter { $0.lastPathComponent.hasPrefix("v") }
                .sorted { $0.lastPathComponent.compare($1.lastPathComponent, options: [.numeric]) == .orderedDescending }
            for dir in dirs {
                list.append(dir.appendingPathComponent("bin/node"))
            }
        }

        list += [
            home.appendingPathComponent(".volta/bin/node"),
            home.appendingPathComponent(".fnm/current/bin/node"),
            home.appendingPathComponent(".asdf/shims/node"),
            home.appendingPathComponent(".n/bin/node"),
        ]
        return list
    }

    private static func viaLoginShell() -> (URL, String)? {
        guard let raw = runString(["/bin/zsh", "-lc", "command -v node"], timeout: 6)?
            .trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else { return nil }
        let url = URL(fileURLWithPath: raw)
        guard FileManager.default.isExecutableFile(atPath: url.path), let version = version(of: url) else { return nil }
        return (url, version)
    }

    private static func runString(_ args: [String], timeout: TimeInterval = 4) -> String? {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        proc.arguments = args
        let pipe = Pipe()
        proc.standardOutput = pipe
        proc.standardError = Pipe()
        var output = Data()
        pipe.fileHandleForReading.readabilityHandler = { handle in
            output.append(handle.availableData)
        }
        do {
            try proc.run()
        } catch {
            return nil
        }
        let deadline = Date().addingTimeInterval(timeout)
        while proc.isRunning && Date() < deadline {
            RunLoop.current.run(mode: .default, before: deadline)
        }
        if proc.isRunning {
            proc.terminate()
        }
        return String(data: output, encoding: .utf8)
    }
}
