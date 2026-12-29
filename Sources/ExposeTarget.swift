import AppKit
import CoreGraphics

enum ExposeTarget {
    private static let ignoredBundleIDs: Set<String> = [
        "com.apple.dock",
        "com.apple.WindowManager",
        "com.apple.controlcenter",
        "com.apple.notificationcenterui",
        "com.apple.UserNotificationCenter",
        "com.apple.loginwindow",
        "io.builtanyway.AppExposeRestore"
    ]

    /// App Exposé belongs to the app that was frontmost when it opened.
    /// Another app can still have a window on screen when that front app has
    /// none, so visible windows are only a fallback.
    static func application(fallback: NSRunningApplication?) -> NSRunningApplication? {
        let visible = visibleApplications()
        let liveFallback = (fallback?.isTerminated == false) ? fallback : nil
        guard let pid = selectedPID(
            visiblePIDs: visible.map(\.processIdentifier),
            fallbackPID: liveFallback?.processIdentifier
        ) else { return nil }
        if let liveFallback, liveFallback.processIdentifier == pid { return liveFallback }
        return visible.first(where: { $0.processIdentifier == pid })
            ?? NSRunningApplication(processIdentifier: pid)
    }

    static func selectedPID(visiblePIDs: [pid_t], fallbackPID: pid_t?) -> pid_t? {
        if let fallbackPID { return fallbackPID }
        if visiblePIDs.count == 1 { return visiblePIDs[0] }
        return visiblePIDs.first
    }

    static func visibleApplications() -> [NSRunningApplication] {
        let windows = (CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]]) ?? []
        var seen: Set<pid_t> = []
        var apps: [NSRunningApplication] = []
        for info in windows {
            guard let layer = info[kCGWindowLayer as String] as? Int, layer == 0,
                  let pidValue = info[kCGWindowOwnerPID as String] as? Int,
                  let bounds = info[kCGWindowBounds as String] as? [String: Any],
                  let width = cgFloat(bounds["Width"]), width >= 80,
                  let height = cgFloat(bounds["Height"]), height >= 80 else { continue }
            let pid = pid_t(pidValue)
            guard seen.insert(pid).inserted,
                  pid != ProcessInfo.processInfo.processIdentifier,
                  let app = NSRunningApplication(processIdentifier: pid),
                  !app.isTerminated else { continue }
            if let bundleID = app.bundleIdentifier, ignoredBundleIDs.contains(bundleID) { continue }
            apps.append(app)
        }
        return apps
    }

    private static func cgFloat(_ value: Any?) -> CGFloat? {
        if let number = value as? CGFloat { return number }
        if let number = value as? Double { return CGFloat(number) }
        if let number = value as? Int { return CGFloat(number) }
        if let number = value as? NSNumber { return CGFloat(truncating: number) }
        return nil
    }
}
