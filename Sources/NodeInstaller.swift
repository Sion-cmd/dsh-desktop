import Foundation

/// Downloads the official Node.js prebuilt binary (verified against
/// SHASUMS256.txt) and installs it into the app's own support directory:
///   ~/Library/Application Support/DeepSeekHarness/node/v<version>/bin/node
///
/// No admin password is needed (everything lives under the user's Library)
/// and the system's existing Node installation is never touched.
final class NodeInstaller: NSObject, URLSessionDownloadDelegate {

    /// The Node version this app installs when none is available.
    static let defaultVersion = "24.14.0"

    /// Official download page shown in the install prompt (clickable).
    static let officialDownloadPage = URL(string: "https://nodejs.org/en/download")!

    /// Called on the main queue with (fraction, human-readable status).
    var onProgress: ((Double, String) -> Void)?

    struct NodeInstallResult {
        let nodeURL: URL
        let version: String
    }

    enum InstallError: LocalizedError {
        case downloadFailed(String)
        case checksumFetchFailed
        case checksumMismatch
        case extractionFailed(String)

        var errorDescription: String? {
            switch self {
            case .downloadFailed(let detail):
                return "下载失败：\(detail)"
            case .checksumFetchFailed:
                return "无法获取官方校验文件 SHASUMS256.txt"
            case .checksumMismatch:
                return "下载文件校验失败（SHA-256 不匹配），已丢弃。请重试"
            case .extractionFailed(let detail):
                return "解压安装失败：\(detail)"
            }
        }
    }

    private var session: URLSession?
    private var completion: ((Result<NodeInstallResult, Error>) -> Void)?
    private var expectedVersion = ""
    private var arch = ""

    // MARK: - Public API

    func install(version: String, completion: @escaping (Result<NodeInstallResult, Error>) -> Void) {
        self.completion = completion
        expectedVersion = version
        arch = Self.machineArch()

        guard let base = supportDir() else {
            finish(.failure(InstallError.extractionFailed("无法创建应用数据目录")))
            return
        }
        // Ensure the download staging directory exists.
        let staging = base.appendingPathComponent("node/.downloads", isDirectory: true)
        try? FileManager.default.createDirectory(at: staging, withIntermediateDirectories: true)

        let url = URL(string: "https://nodejs.org/dist/v\(version)/node-v\(version)-darwin-\(arch).tar.gz")!
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 60
        config.timeoutIntervalForResource = 30 * 60
        session = URLSession(configuration: config, delegate: self, delegateQueue: nil)
        session?.downloadTask(with: url).resume()
    }

    func cancel() {
        session?.invalidateAndCancel()
        completion = nil
    }

    // MARK: - URLSessionDownloadDelegate

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                    didWriteData bytesWritten: Int64, totalBytesWritten: Int64,
                    totalBytesExpectedToWrite: Int64) {
        let mb = Double(totalBytesWritten) / 1_048_576
        let text: String
        if totalBytesExpectedToWrite > 0 {
            let total = Double(totalBytesExpectedToWrite) / 1_048_576
            text = String(format: "正在下载 Node.js v%@ … %.1f / %.1f MB", expectedVersion, mb, total)
        } else {
            text = String(format: "正在下载 Node.js v%@ … %.1f MB", expectedVersion, mb)
        }
        let fraction = totalBytesExpectedToWrite > 0
            ? Double(totalBytesWritten) / Double(totalBytesExpectedToWrite)
            : 0
        DispatchQueue.main.async { [weak self] in
            self?.onProgress?(fraction, text)
        }
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                    didFinishDownloadingTo location: URL) {
        // The delegate must consume the temp file quickly; move it first,
        // then do the slow verification/extraction on a background queue.
        guard let staging = supportDir()?.appendingPathComponent("node/.downloads", isDirectory: true) else {
            finish(.failure(InstallError.downloadFailed("无法创建下载目录")))
            return
        }
        let dest = staging.appendingPathComponent("node-v\(expectedVersion)-darwin-\(arch).tar.gz")
        do {
            try? FileManager.default.removeItem(at: dest)
            try FileManager.default.moveItem(at: location, to: dest)
        } catch {
            finish(.failure(InstallError.downloadFailed(error.localizedDescription)))
            return
        }
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            self?.verifyAndExtract(tarball: dest)
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        if let error, completion != nil {
            finish(.failure(InstallError.downloadFailed(error.localizedDescription)))
        }
    }

    // MARK: - Verification + extraction

    private func verifyAndExtract(tarball: URL) {
        onProgressDispatch(0.98, "正在校验下载文件…")

        // Fetch the official checksum list.
        var sumText = ""
        let sumURL = URL(string: "https://nodejs.org/dist/v\(expectedVersion)/SHASUMS256.txt")!
        var request = URLRequest(url: sumURL)
        request.timeoutInterval = 30
        let semaphore = DispatchSemaphore(value: 0)
        URLSession.shared.dataTask(with: request) { data, _, _ in
            sumText = data.flatMap { String(data: $0, encoding: .utf8) } ?? ""
            semaphore.signal()
        }.resume()
        semaphore.wait()

        let fileName = tarball.lastPathComponent
        let expected = sumText.split(separator: "\n")
            .first { $0.contains(fileName) }?
            .split(separator: " ").first
            .map { String($0).lowercased() }
        guard let expected, let actual = sha256(of: tarball), actual.lowercased() == expected else {
            try? FileManager.default.removeItem(at: tarball)
            finish(.failure(InstallError.checksumMismatch))
            return
        }

        onProgressDispatch(0.99, "正在安装 Node.js v\(expectedVersion) …")

        guard let base = supportDir() else {
            finish(.failure(InstallError.extractionFailed("无法创建应用数据目录")))
            return
        }
        let nodeRoot = base.appendingPathComponent("node", isDirectory: true)
        let versionDir = nodeRoot.appendingPathComponent("v\(expectedVersion)", isDirectory: true)
        let staging = nodeRoot.appendingPathComponent(".staging-\(expectedVersion)", isDirectory: true)

        do {
            try FileManager.default.createDirectory(at: staging, withIntermediateDirectories: true)
            try? FileManager.default.removeItem(at: versionDir)

            let tar = Process()
            tar.executableURL = URL(fileURLWithPath: "/usr/bin/tar")
            tar.arguments = ["-xzf", tarball.path, "-C", staging.path]
            try tar.run()
            tar.waitUntilExit()
            guard tar.terminationStatus == 0 else {
                throw InstallError.extractionFailed("tar 退出码 \(tar.terminationStatus)")
            }

            let extracted = staging.appendingPathComponent("node-v\(expectedVersion)-darwin-\(arch)")
            try FileManager.default.moveItem(at: extracted, to: versionDir)
            try? FileManager.default.removeItem(at: tarball)
            try? FileManager.default.removeItem(at: staging)

            let nodeBin = versionDir.appendingPathComponent("bin/node")
            guard FileManager.default.isExecutableFile(atPath: nodeBin.path) else {
                throw InstallError.extractionFailed("未找到 node 可执行文件")
            }
            finish(.success(NodeInstallResult(nodeURL: nodeBin, version: expectedVersion)))
        } catch {
            finish(.failure(error))
        }
    }

    // MARK: - Helpers

    private func onProgressDispatch(_ fraction: Double, _ text: String) {
        DispatchQueue.main.async { [weak self] in
            self?.onProgress?(fraction, text)
        }
    }

    private func finish(_ result: Result<NodeInstallResult, Error>) {
        DispatchQueue.main.async { [weak self] in
            guard let self, let completion = self.completion else { return }
            self.completion = nil
            completion(result)
        }
    }

    private func supportDir() -> URL? {
        guard let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else {
            return nil
        }
        let dir = base.appendingPathComponent("DeepSeekHarness", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private func sha256(of file: URL) -> String? {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/shasum")
        proc.arguments = ["-a", "256", file.path]
        let pipe = Pipe()
        proc.standardOutput = pipe
        proc.standardError = Pipe()
        do {
            try proc.run()
        } catch {
            return nil
        }
        proc.waitUntilExit()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        guard let line = String(data: data, encoding: .utf8) else { return nil }
        return line.split(separator: " ").first.map(String.init)
    }

    /// Kernel architecture: "arm64" or "x86_64". When the app runs under
    /// Rosetta this reports the translated arch, which matches the correct
    /// binary to download.
    private static func machineArch() -> String {
        var uts = utsname()
        uname(&uts)
        let mirror = Mirror(reflecting: uts.machine)
        let bytes = mirror.children.map { $0.value as! Int8 }
        let chars = bytes.prefix { $0 != 0 }.map { Character(UnicodeScalar(UInt8(bitPattern: $0))) }
        return String(chars)
    }
}
