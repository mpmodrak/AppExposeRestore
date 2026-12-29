import AppKit

final class SettingsWindowController: NSWindowController {
    private let preferences: AppPreferences
    private let automaticToggle = NSButton(checkboxWithTitle: L10n.text("settings.automatic"),
                                           target: nil, action: nil)
    private let menuBarToggle = NSButton(checkboxWithTitle: L10n.text("settings.menuBar"),
                                         target: nil, action: nil)
    private let previewToggle = NSButton(checkboxWithTitle: L10n.text("settings.previews"),
                                         target: nil, action: nil)
    private let launchToggle = NSButton(checkboxWithTitle: L10n.text("settings.launchAtLogin"),
                                        target: nil, action: nil)
    private let accessibilityStatus = NSTextField(labelWithString: "")
    private let previewStatus = NSTextField(labelWithString: "")
    private let accessibilityButton = NSButton(title: L10n.text("settings.openAccessibility"),
                                               target: nil, action: nil)
    private let previewButton = NSButton(title: L10n.text("settings.openScreenRecording"),
                                         target: nil, action: nil)
    private let resetButton = NSButton(title: L10n.text("settings.resetPosition"),
                                       target: nil, action: nil)
    private let hint = NSTextField(wrappingLabelWithString: L10n.text("settings.hint"))
    var onChange: (() -> Void)?
    var onResetPosition: (() -> Void)?

    init(preferences: AppPreferences) {
        self.preferences = preferences
        let window = EscapeCloseWindow(contentRect: NSRect(x: 0, y: 0, width: 500, height: 360),
                                       styleMask: [.titled, .closable], backing: .buffered, defer: false)
        window.title = L10n.text("settings.windowTitle")
        window.isReleasedWhenClosed = false
        super.init(window: window)
        configure(window)
        syncControls()
        fitToContent(window)
        window.center()
    }

    required init?(coder: NSCoder) { nil }

    func present() {
        syncControls()
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func syncControls() {
        automaticToggle.state = preferences.automaticDisplay ? .on : .off
        menuBarToggle.state = preferences.showMenuBarIcon ? .on : .off
        previewToggle.state = preferences.showPreviews ? .on : .off
        launchToggle.state = LaunchAtLogin.isEnabled ? .on : .off
        accessibilityStatus.stringValue = Permissions.accessibilityTrusted
            ? L10n.text("settings.accessibilityReady")
            : L10n.text("settings.accessibilityNeeded")
        if !preferences.showPreviews {
            previewStatus.stringValue = L10n.text("settings.previewsOff")
        } else if Permissions.screenRecordingTrusted {
            previewStatus.stringValue = L10n.text("settings.previewsReady")
        } else {
            previewStatus.stringValue = L10n.text("settings.previewsNeeded")
        }
        previewButton.isEnabled = preferences.showPreviews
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
            stack.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 26),
            stack.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -26),
            stack.topAnchor.constraint(equalTo: content.topAnchor, constant: 24),
            stack.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -24)
        ])

        let heading = NSTextField(labelWithString: L10n.text("settings.heading"))
        heading.font = .systemFont(ofSize: 17, weight: .semibold)
        stack.addArrangedSubview(heading)

        for (control, action) in [
            (automaticToggle, #selector(automaticChanged(_:))),
            (menuBarToggle, #selector(menuBarChanged(_:))),
            (previewToggle, #selector(previewChanged(_:))),
            (launchToggle, #selector(launchChanged(_:)))
        ] {
            control.target = self
            control.action = action
            stack.addArrangedSubview(control)
        }

        accessibilityStatus.font = .systemFont(ofSize: 12)
        previewStatus.font = .systemFont(ofSize: 12)
        accessibilityStatus.textColor = .secondaryLabelColor
        previewStatus.textColor = .secondaryLabelColor
        stack.addArrangedSubview(accessibilityStatus)
        stack.addArrangedSubview(previewStatus)

        accessibilityButton.bezelStyle = .rounded
        previewButton.bezelStyle = .rounded
        resetButton.bezelStyle = .rounded
        accessibilityButton.target = self
        accessibilityButton.action = #selector(openAccessibility)
        previewButton.target = self
        previewButton.action = #selector(openScreenRecording)
        resetButton.target = self
        resetButton.action = #selector(resetPosition)

        let buttons = NSStackView(views: [accessibilityButton, previewButton, resetButton])
        buttons.orientation = .horizontal
        buttons.spacing = 8
        stack.addArrangedSubview(buttons)

        hint.font = .systemFont(ofSize: 12)
        hint.textColor = .secondaryLabelColor
        hint.preferredMaxLayoutWidth = 448
        stack.addArrangedSubview(hint)
    }

    private func fitToContent(_ window: NSWindow) {
        guard let content = window.contentView else { return }
        content.layoutSubtreeIfNeeded()
        let fitting = content.fittingSize
        let width = max(500, fitting.width)
        window.setContentSize(NSSize(width: width, height: max(fitting.height, 260)))
    }

    @objc private func automaticChanged(_ sender: NSButton) {
        preferences.automaticDisplay = sender.state == .on
        onChange?()
    }

    @objc private func menuBarChanged(_ sender: NSButton) {
        preferences.showMenuBarIcon = sender.state == .on
        onChange?()
    }

    @objc private func previewChanged(_ sender: NSButton) {
        preferences.showPreviews = sender.state == .on
        syncControls()
        onChange?()
    }

    @objc private func launchChanged(_ sender: NSButton) {
        let enabled = sender.state == .on
        if !LaunchAtLogin.setEnabled(enabled) {
            NSSound.beep()
        }
        launchToggle.state = LaunchAtLogin.isEnabled ? .on : .off
    }

    @objc private func openAccessibility() {
        _ = Permissions.promptForAccessibility()
        Permissions.openAccessibilitySettings()
        syncControls()
    }

    @objc private func openScreenRecording() {
        _ = Permissions.requestScreenRecording()
        if !Permissions.screenRecordingTrusted {
            Permissions.openScreenRecordingSettings()
        }
        syncControls()
    }

    @objc private func resetPosition() {
        preferences.resetStripPosition()
        onResetPosition?()
    }
}
