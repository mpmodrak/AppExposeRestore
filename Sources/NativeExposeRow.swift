import AppKit
import ApplicationServices
import CoreGraphics

/// macOS 26 still draws a minimized-window row in App Exposé. Dock exposes that
/// overview through Accessibility, which lets the strip sit in the remaining
/// gap instead of covering visible windows or the native thumbnails.
enum NativeExposeRow {
    struct Layout: Equatable {
        var nativeRow: CGRect?
        var nativeContentTop: CGFloat?
        var visibleWindows: [CGRect]
    }

    static func appKitFrame() -> CGRect? {
        currentLayout()?.nativeRow
    }

    static func currentLayout() -> Layout? {
        guard let dock = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first else {
            return nil
        }
        let app = AXUIElementCreateApplication(dock.processIdentifier)
        AXUIElementSetMessagingTimeout(app, 0.2)
        guard let expose = exposeGroup(in: app, depth: 0) else { return nil }
        let primaryMaxY = NSScreen.screens.first(where: { $0.frame.origin == .zero })?.frame.maxY
            ?? NSScreen.main?.frame.maxY
            ?? 0
        return layout(from: expose, primaryMaxY: primaryMaxY)
    }

    static func appKitRect(fromAX ax: CGRect, primaryMaxY: CGFloat) -> CGRect {
        CGRect(x: ax.origin.x,
               y: primaryMaxY - ax.origin.y - ax.height,
               width: ax.width,
               height: ax.height)
    }

    /// The native row is a wide list near the bottom of the overview. Dock's
    /// icon list is shorter, so height separates the two.
    static func isMinimizedList(_ frame: CGRect) -> Bool {
        frame.width >= 400 && frame.height >= 120 && frame.height <= 280
    }

    static func isVisibleWindow(_ frame: CGRect) -> Bool {
        frame.width >= 80 && frame.height >= 80
    }

    private static func layout(from expose: AXUIElement, primaryMaxY: CGFloat) -> Layout {
        var nativeAX: CGRect?
        var thumbTopAX: CGFloat?
        var visibleAX: [CGRect] = []
        collect(from: expose, depth: 0, nativeAX: &nativeAX, thumbTopAX: &thumbTopAX, visibleAX: &visibleAX)
        let nativeRow = nativeAX.map { appKitRect(fromAX: $0, primaryMaxY: primaryMaxY) }
        let nativeContentTop = thumbTopAX.map { primaryMaxY - $0 }
        let visibleWindows = visibleAX.map { appKitRect(fromAX: $0, primaryMaxY: primaryMaxY) }
        return Layout(nativeRow: nativeRow, nativeContentTop: nativeContentTop, visibleWindows: visibleWindows)
    }

    private static func collect(
        from element: AXUIElement,
        depth: Int,
        nativeAX: inout CGRect?,
        thumbTopAX: inout CGFloat?,
        visibleAX: inout [CGRect]
    ) {
        guard depth <= 6 else { return }
        let elementRole = role(of: element)
        if elementRole == (kAXListRole as String), let frame = frame(of: element), isMinimizedList(frame) {
            if nativeAX == nil || frame.minY > nativeAX!.minY {
                nativeAX = frame
                thumbTopAX = thumbnailTop(in: element) ?? frame.minY
            }
            return
        }
        if elementRole == (kAXButtonRole as String), let frame = frame(of: element), isVisibleWindow(frame) {
            visibleAX.append(frame)
        }
        guard let children = copy(element, kAXChildrenAttribute as String) as? [AXUIElement] else { return }
        for child in children {
            collect(from: child, depth: depth + 1, nativeAX: &nativeAX, thumbTopAX: &thumbTopAX, visibleAX: &visibleAX)
        }
    }

    private static func thumbnailTop(in list: AXUIElement) -> CGFloat? {
        guard let children = copy(list, kAXChildrenAttribute as String) as? [AXUIElement] else { return nil }
        var top: CGFloat?
        for child in children {
            guard role(of: child) == (kAXButtonRole as String),
                  let frame = frame(of: child),
                  frame.width >= 40, frame.height >= 40 else { continue }
            top = min(top ?? frame.minY, frame.minY)
        }
        return top
    }

    private static func exposeGroup(in element: AXUIElement, depth: Int) -> AXUIElement? {
        guard depth <= 5 else { return nil }
        if containsMinimizedList(element, depth: 0) && depth > 0 {
            return element
        }
        guard let children = copy(element, kAXChildrenAttribute as String) as? [AXUIElement] else { return nil }
        for child in children {
            if let found = exposeGroup(in: child, depth: depth + 1) {
                return found
            }
        }
        return nil
    }

    private static func containsMinimizedList(_ element: AXUIElement, depth: Int) -> Bool {
        guard depth <= 4 else { return false }
        if role(of: element) == (kAXListRole as String), let frame = frame(of: element), isMinimizedList(frame) {
            return true
        }
        guard let children = copy(element, kAXChildrenAttribute as String) as? [AXUIElement] else { return false }
        return children.contains { containsMinimizedList($0, depth: depth + 1) }
    }

    private static func role(of element: AXUIElement) -> String? {
        copy(element, kAXRoleAttribute as String) as? String
    }

    private static func frame(of element: AXUIElement) -> CGRect? {
        guard let rawPosition = copy(element, kAXPositionAttribute as String),
              let rawSize = copy(element, kAXSizeAttribute as String),
              CFGetTypeID(rawPosition) == AXValueGetTypeID(),
              CFGetTypeID(rawSize) == AXValueGetTypeID() else { return nil }
        var position = CGPoint.zero
        var size = CGSize.zero
        guard AXValueGetValue(rawPosition as! AXValue, .cgPoint, &position),
              AXValueGetValue(rawSize as! AXValue, .cgSize, &size) else { return nil }
        return CGRect(origin: position, size: size)
    }

    private static func copy(_ element: AXUIElement, _ attribute: String) -> AnyObject? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success else { return nil }
        return value
    }
}
