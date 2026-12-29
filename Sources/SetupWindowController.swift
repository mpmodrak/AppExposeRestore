import AppKit

final class EscapeCloseWindow: NSWindow {
    override func cancelOperation(_ sender: Any?) {
        performClose(sender)
    }
}

final class SetupWindowController: NSWindowController {
    private let heading = NSTextField(labelWithString: L10n.text("setup.heading"))
    private let body = NSTextField(wrappingLabelWithString: L10n.text("setup.body"))
    private let accessibilityStatus = NSTextField(labelWithString: "")
    private let previewStatus = NSTextField(labelWithString: "")
    private let accessibilityButton = NSButton(title: L10n.text("setup.allowAccessibility"),
                                               target: nil, action: nil)
    private let previewButton = NSButton(title: L10n.text("setup.allowPreviews"),
                                         target: nil, action: nil)
    private let continueButton = NSButton(title: L10n.text("setup.continue"),
                                          target: nil, action: nil)
    var onFinished: (() -> Void)?

    init() {
        let window = EscapeCloseWindow(contentRect: NSRect(x: 0, y: 0, width: 520, height: 340),
                                       styleMask: [.titled, .closable], backing: .buffered, defer: false)
        window.title = L10n.text("setup.windowTitle")
        window.isReleasedWhenClosed = false
        super.init(window: window)
        configure(window)
        refresh()
        fitToContent(window)
        window.center()
    }

    required init?(coder: NSCoder) { nil }

    func present() {
        refresh()
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func refresh() {
        let accessibilityReady = Permissions.accessibilityTrusted
        accessibilityStatus.stringValue = accessibilityReady
            ? L10n.text("setup.accessibilityReady")
            : L10n.text("setup.accessibilityNeeded")
        accessibilityButton.isEnabled = !accessibilityReady
        accessibilityButton.isHidden = accessibilityReady

        if !AppPreferences().showPreviews {
            previewStatus.stringValue = L10n.text("setup.previewsOff")
            previewButton.isEnabled = false
            previewButton.isHidden = true
        } else if Permissions.screenRecordingTrusted {
            previewStatus.stringValue = L10n.text("setup.previewsReady")
            previewButton.isEnabled = false
            previewButton.isHidden = true
        } else {
            previewStatus.stringValue = L10n.text("setup.previewsNeeded")
            previewButton.isEnabled = true
            previewButton.isHidden = false
        }
        continueButton.isEnabled = accessibilityReady
        let previewsSettled = !AppPreferences().showPreviews || Permissions.screenRecordingTrusted
        heading.stringValue = (accessibilityReady && previewsSettled)
            ? L10n.text("setup.headingReady")
            : L10n.text("setup.heading")
        if let window { fitToContent(window) }
    }

    private func configure(_ window: NSWindow) {
        guard let content = window.contentView else { return }
        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 12
        stack.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 28),
            stack.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -28),
            stack.topAnchor.constraint(equalTo: content.topAnchor, constant: 24),
            stack.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -24)
        ])

        heading.font = .systemFont(ofSize: 20, weight: .semibold)
        body.font = .systemFont(ofSize: 13)
        body.textColor = .secondaryLabelColor
        body.preferredMaxLayoutWidth = 464

        accessibilityStatus.font = .systemFont(ofSize: 13, weight: .medium)
        previewStatus.font = .systemFont(ofSize: 13, weight: .medium)

        accessibilityButton.bezelStyle = .rounded
        previewButton.bezelStyle = .rounded
        continueButton.bezelStyle = .rounded
        continueButton.keyEquivalent = "\r"

        accessibilityButton.target = self
        accessibilityButton.action = #selector(allowAccessibility)
        previewButton.target = self
        previewButton.action = #selector(allowPreviews)
        continueButton.target = self
        continueButton.action = #selector(finish)

        stack.addArrangedSubview(heading)
        stack.addArrangedSubview(body)
        stack.addArrangedSubview(accessibilityStatus)
        stack.addArrangedSubview(accessibilityButton)
        stack.addArrangedSubview(previewStatus)
        stack.addArrangedSubview(previewButton)
        stack.addArrangedSubview(continueButton)
    }

    private func fitToContent(_ window: NSWindow) {
        guard let content = window.contentView else { return }
        content.layoutSubtreeIfNeeded()
        let fitting = content.fittingSize
        window.setContentSize(NSSize(width: max(520, fitting.width), height: max(fitting.height, 240)))
    }

    @objc private func allowAccessibility() {
        _ = Permissions.promptForAccessibility()
        Permissions.openAccessibilitySettings()
        refresh()
    }

    @objc private func allowPreviews() {
        _ = Permissions.requestScreenRecording()
        if !Permissions.screenRecordingTrusted {
            Permissions.openScreenRecordingSettings()
        }
        refresh()
    }

    @objc private func finish() {
        AppPreferences().didCompleteSetup = true
        window?.close()
        onFinished?()
    }
}
