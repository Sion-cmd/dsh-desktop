import AppKit

/// Full-window overlay used during startup: a spinner + status line, and an
/// error state with a Retry button.
final class OverlayView: NSView {

    var onRetry: (() -> Void)?

    private let spinner = NSProgressIndicator()
    private let statusLabel = NSTextField(labelWithString: "正在启动 DeepSeek Harness…")
    private let errorLabel = NSTextField(wrappingLabelWithString: "")
    private let retryButton = NSButton(title: "重试", target: nil, action: nil)

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.backgroundColor = NSColor.windowBackgroundColor.cgColor

        spinner.style = .spinning
        spinner.controlSize = .large
        spinner.startAnimation(nil)

        statusLabel.font = .systemFont(ofSize: 15)
        statusLabel.alignment = .center

        errorLabel.font = .systemFont(ofSize: 13)
        errorLabel.textColor = .secondaryLabelColor
        errorLabel.alignment = .center
        errorLabel.isHidden = true

        retryButton.bezelStyle = .rounded
        retryButton.target = self
        retryButton.action = #selector(retryClicked)
        retryButton.isHidden = true

        for v in [spinner, statusLabel, errorLabel, retryButton] {
            v.translatesAutoresizingMaskIntoConstraints = false
            addSubview(v)
        }

        NSLayoutConstraint.activate([
            spinner.centerXAnchor.constraint(equalTo: centerXAnchor),
            spinner.centerYAnchor.constraint(equalTo: centerYAnchor, constant: -44),
            statusLabel.topAnchor.constraint(equalTo: spinner.bottomAnchor, constant: 26),
            statusLabel.centerXAnchor.constraint(equalTo: centerXAnchor),
            statusLabel.leadingAnchor.constraint(greaterThanOrEqualTo: leadingAnchor, constant: 48),
            statusLabel.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -48),
            errorLabel.topAnchor.constraint(equalTo: spinner.bottomAnchor, constant: 26),
            errorLabel.centerXAnchor.constraint(equalTo: centerXAnchor),
            errorLabel.leadingAnchor.constraint(greaterThanOrEqualTo: leadingAnchor, constant: 56),
            errorLabel.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -56),
            retryButton.topAnchor.constraint(equalTo: errorLabel.bottomAnchor, constant: 18),
            retryButton.centerXAnchor.constraint(equalTo: centerXAnchor),
        ])
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    @objc private func retryClicked() {
        onRetry?()
    }

    func showStatus(_ text: String) {
        spinner.startAnimation(nil)
        spinner.isHidden = false
        statusLabel.stringValue = text
        statusLabel.isHidden = false
        errorLabel.isHidden = true
        retryButton.isHidden = true
        isHidden = false
    }

    func showError(_ text: String) {
        spinner.stopAnimation(nil)
        spinner.isHidden = true
        statusLabel.isHidden = true
        errorLabel.stringValue = text
        errorLabel.isHidden = false
        retryButton.isHidden = false
        isHidden = false
    }

    func hide() {
        spinner.stopAnimation(nil)
        isHidden = true
    }
}
