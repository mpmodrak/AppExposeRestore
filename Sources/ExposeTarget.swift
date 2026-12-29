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
        "local.moritz.AppExposeRestore"
    ]

    /// App Exposé keeps the target app's visible windows on screen. Prefer that
    /// app when the window list is unambiguous, then fall back to the last
    /// eligible frontmost app so a fully minimized app can still be restored.
    static func application(fallback: NSRunningApplication?) -> NSRunningApplication? {
        let visible = visibleApplications()
        if visible.count == 1 { return visible[0] }
        if let fallback, visible.contains(where: { $0.processIdentifier == fallback.processIdentifier }) {
            return fallback
        }
        if let fallback, !fallback.isTerminated { return fallback }
        return visible.first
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
