import AppKit

// Headless install mode: `DeepSeekHarness --install-node-headless [version]`
// downloads/verifies/installs Node.js into the app's support directory and
// exits. Prints progress lines and a final NODE_INSTALL_OK/FAIL result.
if let flagIndex = CommandLine.arguments.firstIndex(of: "--install-node-headless") {
    let version = CommandLine.arguments.count > flagIndex + 1
        ? CommandLine.arguments[flagIndex + 1]
        : NodeInstaller.defaultVersion
    let installer = NodeInstaller()
    var finished = false
    installer.onProgress = { _, text in
        print(text)
    }
    installer.install(version: version) { result in
        guard !finished else { return }
        finished = true
        switch result {
        case .success(let r):
            print("NODE_INSTALL_OK \(r.nodeURL.path) \(r.version)")
            exit(0)
        case .failure(let error):
            print("NODE_INSTALL_FAIL \(error.localizedDescription)")
            exit(1)
        }
    }
    RunLoop.main.run()
}

// Normal GUI entry point: build the application object, install the delegate,
// and run.
let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.regular)
app.run()
