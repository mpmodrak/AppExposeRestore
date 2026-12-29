import AppKit
import ApplicationServices
import CoreGraphics

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let detector = ExposeSurface()
    private let strip = MinimizedStrip()
    private let preferences = AppPreferences()
    private var settingsWindow: SettingsWindowController?
    private var setupWindow: SetupWindowController?
    private var statusItem: NSStatusItem?
    private var menu: NSMenu!
    private var showItem: NSMenuItem!
    private var permissionItem: NSMenuItem!
    private var previewPermissionItem: NSMenuItem!
    private var diagnosticItem: NSMenuItem!
    private var automaticItem: NSMenuItem!
    private var lastApplication: NSRunningApplication?
    private var sessionApplication: NSRunningApplication?
    private var wasExposing = false
    private var sessionDismissed = false
    private var manualDisplay = false
    private var lastLookupAllowed: Bool?
    private var previewGrantPendingRestart = false
    private var timer: Timer?
    private var pollingInterval: TimeInterval = 0.25
    private var pendingRaise: MinimizedWindow?
    private var nextRaiseTime: TimeInterval = 0
    private var pendingRaiseDeadline: TimeInterval = 0
    private var lastShownTitles: [String] = []
    private var lastPermissionRefresh: TimeInterval = 0

    func applicationDidFinishLaunching(_ notification: Notification) {
        strip.onRestoreStarted = { [weak self] in
            // Hide the strip for the rest of this Exposé session immediately.
            // Waiting until restore finishes lets the poller show it again.
            self?.manualDisplay = false
            self?.sessionDismissed = true
            self?.lastShownTitles = []
        }
        strip.onRestore = { [weak self] succeeded in
            self?.manualDisplay = false
            self?.sessionDismissed = true
            self?.lastShownTitles = []
            if !succeeded { NSSound.beep() }
        }
        strip.onClose = { [weak self] in
            self?.manualDisplay = false
            self?.sessionDismissed = true
            self?.lastShownTitles = []
        }
        strip.onBeforeAutomaticRestore = { [weak self] in
            self?.dismissExposeIfNeeded()
        }
        strip.onDeferredRaise = { [weak self] window in
            self?.pendingRaise = window
            self?.nextRaiseTime = ProcessInfo.processInfo.systemUptime + 0.15
            self?.pendingRaiseDeadline = ProcessInfo.processInfo.systemUptime + 2
            RestoreTrace.mark("raise queued for Exposé exit")
        }
        lastApplication = eligible(NSWorkspace.shared.frontmostApplication)
        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(applicationActivated(_:)),
            name: NSWorkspace.didActivateApplicationNotification, object: nil
        )
        configureMenu()
        applyPresentation()
        schedulePolling(every: 0.25)
        presentSetupIfNeeded()
        tick()
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        setupWindow?.refresh()
        settingsWindow?.syncControls()
        updatePermissionItem()
    }

    func applicationWillTerminate(_ notification: Notification) {
        timer?.invalidate()
        NSWorkspace.shared.notificationCenter.removeObserver(self)
        strip.hide()
        pendingRaise = nil
    }

    private func configureMenu() {
        menu = NSMenu()
        menu.delegate = self
        showItem = NSMenuItem(title: L10n.text("menu.showMinimized"), action: #selector(showManually), keyEquivalent: "")
        showItem.target = self
        menu.addItem(showItem)
        automaticItem = NSMenuItem(title: L10n.text("menu.automatic"), action: #selector(toggleAutomatic), keyEquivalent: "")
        automaticItem.target = self
        automaticItem.state = preferences.automaticDisplay ? .on : .off
        menu.addItem(automaticItem)
        menu.addItem(.separator())
        permissionItem = NSMenuItem(title: L10n.text("permission.accessibility.check"), action: #selector(openAccessibilitySettings), keyEquivalent: "")
        permissionItem.target = self
        menu.addItem(permissionItem)
        previewPermissionItem = NSMenuItem(title: L10n.text("permission.preview.check"), action: #selector(requestPreviewPermission), keyEquivalent: "")
        previewPermissionItem.target = self
        menu.addItem(previewPermissionItem)
        diagnosticItem = NSMenuItem(title: L10n.text("diagnostic.notChecked"), action: nil, keyEquivalent: "")
        diagnosticItem.isEnabled = false
        menu.addItem(diagnosticItem)
        menu.addItem(.separator())
        let setupItem = NSMenuItem(title: L10n.text("menu.setup"), action: #selector(showSetup), keyEquivalent: "")
        setupItem.target = self
        menu.addItem(setupItem)
        let settingsItem = NSMenuItem(title: L10n.text("menu.settings"), action: #selector(showSettings), keyEquivalent: ",")
        settingsItem.target = self
        menu.addItem(settingsItem)
        let quitItem = NSMenuItem(title: L10n.text("menu.quit"), action: #selector(quit), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)
        updatePermissionItem()
    }

    private func showStatusItem() {
        guard statusItem == nil else { return }
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.autosaveName = "AppExposeRestore.MainMenu"
        item.button?.image = AppArtwork.menuBarImage()
        item.button?.toolTip = "App Exposé Restore"
        item.menu = menu
        statusItem = item
    }

    private func applyPresentation() {
        if preferences.showMenuBarIcon {
            showStatusItem()
            _ = NSApp.setActivationPolicy(.accessory)
        } else if NSApp.setActivationPolicy(.regular) {
            if let statusItem {
                NSStatusBar.system.removeStatusItem(statusItem)
                self.statusItem = nil
            }
        } else {
            preferences.showMenuBarIcon = true
            showStatusItem()
            settingsWindow?.syncControls()
        }
    }

    private func preferencesChanged() {
        automaticItem.state = preferences.automaticDisplay ? .on : .off
        if !preferences.automaticDisplay, !manualDisplay { strip.hide() }
        applyPresentation()
        setupWindow?.refresh()
        settingsWindow?.syncControls()
    }

    private func eligible(_ app: NSRunningApplication?) -> NSRunningApplication? {
        guard let app, app.processIdentifier != ProcessInfo.processInfo.processIdentifier,
              app.bundleIdentifier != "com.apple.dock",
              app.bundleIdentifier != "com.apple.WindowManager" else { return nil }
        return app
    }

    @objc private func applicationActivated(_ notification: Notification) {
        if let app = eligible(notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication) {
            lastApplication = app
            if manualDisplay { strip.hide(); manualDisplay = false }
        }
        setupWindow?.refresh()
        settingsWindow?.syncControls()
    }

    @objc private func tick() {
        let surface = detector.snapshot()
        let exposing = surface.applicationExpose
        schedulePolling(every: exposing ? 0.05 : 0.25)
        if !exposing, let frontmost = eligible(NSWorkspace.shared.frontmostApplication) {
            lastApplication = frontmost
        }
        if exposing != wasExposing {
            wasExposing = exposing
            sessionDismissed = false
            lastShownTitles = []
            if exposing {
                if let frontmost = eligible(NSWorkspace.shared.frontmostApplication) {
                    lastApplication = frontmost
                }
                sessionApplication = ExposeTarget.application(fallback: lastApplication)
            } else {
                sessionApplication = nil
                if !manualDisplay { strip.hide() }
            }
        }
        if exposing, preferences.automaticDisplay, !sessionDismissed, pendingRaise == nil {
            _ = showForSessionApplication()
        }
        if setupWindow?.window?.isVisible == true {
            setupWindow?.refresh()
        }
        if settingsWindow?.window?.isVisible == true {
            settingsWindow?.syncControls()
        }
        let now = ProcessInfo.processInfo.systemUptime
        if now - lastPermissionRefresh >= 2 {
            lastPermissionRefresh = now
            updatePermissionItem()
        }
        if !surface.overview { completePendingRaise() }
        if pendingRaise != nil, ProcessInfo.processInfo.systemUptime > pendingRaiseDeadline {
            pendingRaise = nil
            RestoreTrace.mark("deferred raise expired")
        }
    }

    private func schedulePolling(every interval: TimeInterval) {
        guard timer == nil || pollingInterval != interval else { return }
        timer?.invalidate()
        pollingInterval = interval
        let next = Timer(timeInterval: interval, repeats: true) { [weak self] _ in self?.tick() }
        next.tolerance = min(interval * 0.2, 0.02)
        RunLoop.main.add(next, forMode: .common)
        timer = next
    }

    func menuWillOpen(_ menu: NSMenu) {
        updatePermissionItem()
        refreshDiagnostic()
    }

    private func refreshDiagnostic() {
        guard Permissions.accessibilityTrusted else {
            diagnosticItem.title = L10n.text("diagnostic.needsAccessibility")
            return
        }
        let app = sessionApplication ?? lastApplication
        guard let app, !app.isTerminated else {
            diagnosticItem.title = L10n.text("diagnostic.noActiveApp")
            return
        }
        let lookup = AccessibilityWindows.minimizedWindows(of: app)
        if let error = lookup.error {
            diagnosticItem.title = L10n.format("diagnostic.axError", error.rawValue)
            return
        }
        diagnosticItem.title = L10n.format(
            lookup.windows.count == 1 ? "diagnostic.oneWindow" : "diagnostic.manyWindows",
            app.localizedName ?? L10n.text("generic.app"), lookup.windows.count
        )
    }

    private func dismissExposeIfNeeded() {
        guard detector.isVisible() else { return }
        ExposeDismissal.request()
        for delay in [0.15, 0.35, 0.6] as [TimeInterval] {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                guard let self, self.detector.isVisible() else { return }
                RestoreTrace.mark("Exposé dismissal retried")
                ExposeDismissal.request()
            }
        }
    }

    private func completePendingRaise() {
        guard let window = pendingRaise,
              ProcessInfo.processInfo.systemUptime >= nextRaiseTime else { return }
        pendingRaise = nil
        guard !window.application.isTerminated else { return }

        RestoreTrace.mark("deferred activate started")
        _ = window.application.activate()
        RestoreTrace.mark("deferred activate returned")
        _ = AccessibilityWindows.raise(window, timeout: 0.9)
    }

    @discardableResult
    private func showForSessionApplication() -> Bool {
        if sessionApplication == nil || sessionApplication?.isTerminated == true {
            sessionApplication = ExposeTarget.application(fallback: lastApplication)
        }
        return show(for: sessionApplication, raiseOnRestore: !wasExposing)
    }

    @discardableResult
    private func show(for app: NSRunningApplication?, raiseOnRestore: Bool) -> Bool {
        guard Permissions.accessibilityTrusted else {
            diagnosticItem.title = L10n.text("diagnostic.needsAccessibility")
            lastLookupAllowed = false
            updatePermissionItem()
            lastPermissionRefresh = ProcessInfo.processInfo.systemUptime
            if setupWindow?.window?.isVisible != true {
                presentSetupIfNeeded(force: true)
            }
            return false
        }
        guard let app, !app.isTerminated else {
            diagnosticItem.title = L10n.text("diagnostic.noActiveApp")
            return false
        }
        let lookup = AccessibilityWindows.minimizedWindows(of: app)
        lastLookupAllowed = lookup.error == nil
        if let error = lookup.error {
            updatePermissionItem()
            lastPermissionRefresh = ProcessInfo.processInfo.systemUptime
            diagnosticItem.title = L10n.format("diagnostic.axError", error.rawValue)
            return false
        }
        let windows = lookup.windows.sorted {
            $0.title.localizedStandardCompare($1.title) == .orderedAscending
        }
        diagnosticItem.title = L10n.format(
            windows.count == 1 ? "diagnostic.oneWindow" : "diagnostic.manyWindows",
            app.localizedName ?? L10n.text("generic.app"), windows.count
        )
        guard !windows.isEmpty else {
            if strip.isVisible { strip.hide() }
            lastShownTitles = []
            return false
        }
        lastShownTitles = windows.map(\.title)
        strip.show(windows, appName: app.localizedName ?? L10n.text("generic.app"),
                   raiseOnRestore: raiseOnRestore, showsPreviews: preferences.showPreviews,
                   aboveNativeRow: detector.isVisible())
        return true
    }

    private func updatePermissionItem() {
        permissionItem?.title = (Permissions.accessibilityTrusted && (lastLookupAllowed ?? true))
            ? L10n.text("permission.accessibility.allowed")
            : L10n.text("permission.accessibility.allow")
        let previewAuthorized = WindowPreviewCapture.isAuthorized
        if previewAuthorized { previewGrantPendingRestart = false }
        if !preferences.showPreviews {
            previewPermissionItem?.title = L10n.text("permission.preview.disabled")
        } else if previewAuthorized {
            previewPermissionItem?.title = L10n.text("permission.preview.active")
        } else if previewGrantPendingRestart {
            previewPermissionItem?.title = L10n.text("permission.preview.restart")
        } else {
            previewPermissionItem?.title = L10n.text("permission.preview.allow")
        }
        previewPermissionItem?.isEnabled = preferences.showPreviews && !previewAuthorized && !previewGrantPendingRestart
        showItem?.isEnabled = lastApplication != nil || sessionApplication != nil
    }

    @objc private func showManually() {
        let app = ExposeTarget.application(fallback: lastApplication)
        manualDisplay = show(for: app, raiseOnRestore: true)
        sessionDismissed = false
    }

    @objc private func toggleAutomatic() {
        preferences.automaticDisplay.toggle()
        automaticItem.state = preferences.automaticDisplay ? .on : .off
        settingsWindow?.syncControls()
        if !preferences.automaticDisplay, !manualDisplay { strip.hide() }
        if preferences.automaticDisplay, wasExposing {
            sessionDismissed = false
            _ = showForSessionApplication()
        }
    }

    private func presentSetupIfNeeded(force: Bool = false) {
        let needsSetup = force || !preferences.didCompleteSetup || !Permissions.accessibilityTrusted
        guard needsSetup else { return }
        showSetup()
    }

    @objc private func showSetup() {
        strip.hide()
        manualDisplay = false
        if setupWindow == nil {
            let controller = SetupWindowController()
            controller.onFinished = { [weak self] in
                self?.preferences.didCompleteSetup = true
                self?.updatePermissionItem()
            }
            setupWindow = controller
        }
        setupWindow?.present()
    }

    @objc private func showSettings() {
        strip.hide()
        manualDisplay = false
        if settingsWindow == nil {
            let controller = SettingsWindowController(preferences: preferences)
            controller.onChange = { [weak self] in self?.preferencesChanged() }
            controller.onResetPosition = { [weak self] in
                self?.strip.hide()
            }
            settingsWindow = controller
        }
        settingsWindow?.present()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !Permissions.accessibilityTrusted || !preferences.didCompleteSetup {
            showSetup()
        } else {
            showSettings()
        }
        return false
    }

    func applicationDockMenu(_ sender: NSApplication) -> NSMenu? {
        let dockMenu = NSMenu()
        let show = NSMenuItem(title: L10n.text("menu.showMinimized"), action: #selector(showManually), keyEquivalent: "")
        show.target = self
        dockMenu.addItem(show)
        let settings = NSMenuItem(title: L10n.text("menu.settings"), action: #selector(showSettings), keyEquivalent: "")
        settings.target = self
        dockMenu.addItem(settings)
        return dockMenu
    }

    @objc private func openAccessibilitySettings() {
        _ = Permissions.promptForAccessibility()
        Permissions.openAccessibilitySettings()
        presentSetupIfNeeded(force: !Permissions.accessibilityTrusted)
    }

    @objc private func requestPreviewPermission() {
        let granted = Permissions.requestScreenRecording()
        previewGrantPendingRestart = granted && !WindowPreviewCapture.isAuthorized
        if !granted { Permissions.openScreenRecordingSettings() }
        updatePermissionItem()
        setupWindow?.refresh()
        settingsWindow?.syncControls()
    }

    @objc private func quit() { NSApp.terminate(nil) }
}
