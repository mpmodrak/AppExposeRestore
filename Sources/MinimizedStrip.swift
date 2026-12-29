import AppKit
import CoreGraphics
import QuartzCore

private final class StripPanel: NSPanel {
    // The panel must be able to become key so App Exposé delivers clicks to it.
    // It stays nonactivating, so the front app does not change.
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

}

/// App Exposé keeps mouse and keyboard handling for Dock. A visible overlay can
/// sit above the overview and still miss input, so the strip captures it itself.
private final class StripEventTap {
    private var tap: CFMachPort?
    private var source: CFRunLoopSource?
    private weak var strip: MinimizedStrip?
    private weak var panel: NSPanel?
    private var capturing = false

    func start(strip: MinimizedStrip, panel: NSPanel) {
        stop()
        self.strip = strip
        self.panel = panel
        let mask = CGEventMask(1 << CGEventType.leftMouseDown.rawValue)
            | CGEventMask(1 << CGEventType.leftMouseUp.rawValue)
            | CGEventMask(1 << CGEventType.leftMouseDragged.rawValue)
            | CGEventMask(1 << CGEventType.mouseMoved.rawValue)
            | CGEventMask(1 << CGEventType.scrollWheel.rawValue)
            | CGEventMask(1 << CGEventType.keyDown.rawValue)
            | CGEventMask(1 << CGEventType.keyUp.rawValue)
        let callback: CGEventTapCallBack = { _, type, event, refcon in
            guard let refcon else { return Unmanaged.passUnretained(event) }
            let tap = Unmanaged<StripEventTap>.fromOpaque(refcon).takeUnretainedValue()
            return tap.handle(type: type, event: event)
        }
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: mask,
            callback: callback,
            userInfo: Unmanaged.passUnretained(self).toOpaque()
        ) else {
            RestoreTrace.mark("strip event tap unavailable")
            return
        }
        self.tap = tap
        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        self.source = source
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        RestoreTrace.mark("strip event tap started")
    }

    func stop() {
        if let tap {
            CGEvent.tapEnable(tap: tap, enable: false)
        }
        if let source {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
        }
        tap = nil
        source = nil
        strip = nil
        panel = nil
        capturing = false
    }

    private func handle(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            return Unmanaged.passUnretained(event)
        }
        guard let strip, let panel, panel.isVisible else {
            return Unmanaged.passUnretained(event)
        }
        if type == .keyDown || type == .keyUp {
            let swallow = strip.handleTapKey(event, isDown: type == .keyDown)
            return swallow ? nil : Unmanaged.passUnretained(event)
        }

        let point = Self.appKitPoint(from: event)
        let inside = panel.frame.contains(point)
        if type == .mouseMoved {
            if inside { strip.handleHover(at: point) }
            return Unmanaged.passUnretained(event)
        }
        if type == .scrollWheel {
            guard inside else { return Unmanaged.passUnretained(event) }
            strip.handleScroll(event)
            return nil
        }
        if type == .leftMouseDown {
            capturing = inside
            if inside {
                strip.handleMouseDown(at: point)
                return nil
            }
            return Unmanaged.passUnretained(event)
        }
        if type == .leftMouseDragged {
            guard capturing else { return Unmanaged.passUnretained(event) }
            strip.handleMouseDragged(at: point)
            return nil
        }
        if type == .leftMouseUp {
            let wasCapturing = capturing
            capturing = false
            guard wasCapturing else { return Unmanaged.passUnretained(event) }
            strip.handleMouseUp(at: point)
            return nil
        }
        return Unmanaged.passUnretained(event)
    }

    /// CGEvent locations use a top-left origin on the primary display.
    /// AppKit windows use a bottom-left origin on that same display.
    static func appKitPoint(from event: CGEvent) -> NSPoint {
        let location = event.location
        let primaryMaxY = NSScreen.screens.first(where: { $0.frame.origin == .zero })?.frame.maxY
            ?? NSScreen.main?.frame.maxY
            ?? 0
        return NSPoint(x: location.x, y: primaryMaxY - location.y)
    }
}

/// Non-key overlay panels ignore the first click unless the hit view accepts it.
private class FirstMouseView: NSView {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

private final class StripButton: NSButton {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

private final class StripDragHandle: NSView {
    private var dragStartMouse: NSPoint?
    private var dragStartOrigin: NSPoint?
    private var didDrag = false

    static func displayID(for screen: NSScreen) -> String {
        if let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber {
            return number.stringValue
        }
        return "\(Int(screen.frame.origin.x))_\(Int(screen.frame.origin.y))_\(Int(screen.frame.size.width))x\(Int(screen.frame.size.height))"
    }

    static func descriptors(for screens: [NSScreen]) -> [ScreenDescriptor] {
        screens.map { screen in
            ScreenDescriptor(id: displayID(for: screen), frame: screen.frame, visibleFrame: screen.visibleFrame)
        }
    }

    static func savedOffset(for screen: NSScreen) -> CGPoint? {
        let id = displayID(for: screen)
        if let map = UserDefaults.standard.dictionary(forKey: AppPreferences.Key.stripOffsets) as? [String: String],
           let raw = map[id] {
            return NSPointFromString(raw)
        }
        if let legacy = UserDefaults.standard.string(forKey: AppPreferences.Key.stripLegacyOrigin) {
            let origin = NSPointFromString(legacy)
            if screen.frame.contains(origin) {
                return StripPlacement.relativeOffset(for: origin, in: screen.visibleFrame)
            }
        }
        return nil
    }

    static func saveOrigin(_ origin: CGPoint, windowFrame: CGRect) {
        let screens = NSScreen.screens
        let descriptors = descriptors(for: screens)
        guard let index = StripPlacement.screenIndex(for: windowFrame, in: descriptors) else { return }
        let target = descriptors[index]
        let offset = StripPlacement.relativeOffset(for: origin, in: target.visibleFrame)
        var map = (UserDefaults.standard.dictionary(forKey: AppPreferences.Key.stripOffsets) as? [String: String]) ?? [:]
        map[target.id] = NSStringFromPoint(offset)
        UserDefaults.standard.set(map, forKey: AppPreferences.Key.stripOffsets)
    }

    static func resetSavedPositions() {
        AppPreferences().resetStripPosition()
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        super.hitTest(point) == nil ? nil : self
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .openHand)
    }

    override func mouseDown(with event: NSEvent) {
        guard let window else { return }
        dragStartMouse = NSEvent.mouseLocation
        dragStartOrigin = window.frame.origin
        didDrag = false
        NSCursor.closedHand.push()
        defer {
            NSCursor.pop()
            if didDrag {
                Self.saveOrigin(window.frame.origin, windowFrame: window.frame)
            }
            dragStartMouse = nil
            dragStartOrigin = nil
            didDrag = false
        }
        // Non-key overlay panels often skip mouseDragged, and nextEvent can miss
        // HID drag events. Poll the button state so App Exposé stays open and
        // the strip follows the pointer.
        while (NSEvent.pressedMouseButtons & (1 << 0)) != 0 {
            moveDrag(in: window)
            RunLoop.current.run(mode: .eventTracking, before: Date(timeIntervalSinceNow: 1.0 / 60.0))
        }
    }

    override func mouseDragged(with event: NSEvent) {
        guard let window else { return }
        moveDrag(in: window)
    }

    private func moveDrag(in window: NSWindow) {
        guard let dragStartMouse, let dragStartOrigin else { return }
        let now = NSEvent.mouseLocation
        let dx = now.x - dragStartMouse.x
        let dy = now.y - dragStartMouse.y
        if hypot(dx, dy) >= 3 { didDrag = true }
        guard didDrag else { return }
        var origin = NSPoint(x: dragStartOrigin.x + dx, y: dragStartOrigin.y + dy)
        if let screen = window.screen ?? NSScreen.main {
            let visible = screen.visibleFrame
            origin.x = min(max(origin.x, visible.minX), max(visible.minX, visible.maxX - window.frame.width))
            origin.y = min(max(origin.y, visible.minY), max(visible.minY, visible.maxY - window.frame.height))
        }
        window.setFrameOrigin(origin)
    }
}

private final class PreviewImageView: FirstMouseView {
    var image: NSImage? {
        didSet { needsDisplay = true }
    }
    var fillsPreview = false {
        didSet { needsDisplay = true }
    }

    override var isOpaque: Bool { false }

    override func draw(_ dirtyRect: NSRect) {
        guard let image, image.size.width > 0, image.size.height > 0 else { return }
        let inset: CGFloat = fillsPreview ? 0 : 22
        let available = bounds.insetBy(dx: inset, dy: inset)
        let scale = fillsPreview
            ? max(available.width / image.size.width, available.height / image.size.height)
            : min(available.width / image.size.width, available.height / image.size.height)
        let drawSize = NSSize(width: image.size.width * scale, height: image.size.height * scale)
        // Window previews are usually taller than the card. Keep the top of the
        // window visible so titles and toolbars stay readable instead of cropping
        // to an empty middle band.
        let drawY = fillsPreview
            ? available.maxY - drawSize.height
            : bounds.midY - drawSize.height / 2
        let drawRect = NSRect(x: bounds.midX - drawSize.width / 2,
                              y: drawY,
                              width: drawSize.width,
                              height: drawSize.height)
        NSGraphicsContext.current?.imageInterpolation = .high
        image.draw(in: drawRect, from: .zero, operation: .sourceOver, fraction: 1)
    }
}

private final class OverflowFadeView: NSView {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

private final class StripCardView: FirstMouseView {
    var onHover: ((Bool) -> Void)?

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: bounds,
                                       options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                       owner: self, userInfo: nil))
    }

    override func mouseEntered(with event: NSEvent) { onHover?(true) }
    override func mouseExited(with event: NSEvent) { onHover?(false) }
}

final class MinimizedStrip: NSObject {
    private var panel: NSPanel?
    private var windows: [MinimizedWindow] = []
    private var raiseOnRestore = true
    private var previewTask: Task<Void, Never>?
    private var previewViews: [Int: PreviewImageView] = [:]
    private var cardViews: [Int: NSView] = [:]
    private var previewRequests: [Int: WindowPreviewRequest] = [:]
    private var previewQueue: [WindowPreviewRequest] = []
    private var requestedPreviews: Set<Int> = []
    private var scrollObserver: NSObjectProtocol?
    private var localKeyMonitor: Any?
    private var globalKeyMonitor: Any?
    private let eventTap = StripEventTap()
    private weak var previewScroll: NSScrollView?
    private weak var closeButton: NSButton?
    private weak var dragHandle: NSView?
    private var previewLeftInset: CGFloat = 0
    private var generation = 0
    private var selectedIndex = 0
    private var appName = ""
    private var showsPreviews = false
    private var aboveNativeRow = false
    private var compact = false
    private var cardPitch: CGFloat = 216
    private var stripHeight: CGFloat = 212
    private var compactHeadingWidth: CGFloat = StripPlacement.compactHeadingMin
    private var chromeWidth: CGFloat {
        compact ? compactHeadingWidth + StripPlacement.compactCloseReserve : 32
    }
    private var placementScreenID: String?
    private var pressedCard: Int?
    private var pressedClose = false
    private var dragging = false
    private var didDrag = false
    private var dragStartMouse: NSPoint?
    private var dragStartOrigin: NSPoint?
    var onRestore: ((Bool) -> Void)?
    var onRestoreStarted: (() -> Void)?
    var onClose: (() -> Void)?
    var onBeforeAutomaticRestore: (() -> Void)?
    var onDeferredRaise: ((MinimizedWindow) -> Void)?

    var isVisible: Bool { panel?.isVisible == true }

    var currentTitles: [String] { windows.map(\.title) }

    static func resetSavedPositions() {
        StripDragHandle.resetSavedPositions()
    }

    func show(_ windows: [MinimizedWindow], appName: String, raiseOnRestore: Bool,
              showsPreviews: Bool, aboveNativeRow: Bool) {
        guard !windows.isEmpty else { hide(); return }
        let mouse = NSEvent.mouseLocation
        let screens = NSScreen.screens
        let descriptors = StripDragHandle.descriptors(for: screens)
        let fallbackIndex = NSScreen.main.flatMap { main in screens.firstIndex(of: main) }
        guard let screenIndex = StripPlacement.targetScreenIndex(
            screens: descriptors,
            mouse: mouse,
            fallbackIndex: fallbackIndex
        ) else { return }
        let screen = screens[screenIndex]
        let metrics = currentMetrics(for: screen, aboveNativeRow: aboveNativeRow)
        let sameWindows = isVisible && self.windows.map(\.title) == windows.map(\.title)
            && self.appName == appName && self.raiseOnRestore == raiseOnRestore
        if sameWindows, compact == metrics.compact, abs(stripHeight - metrics.height) < 1 {
            self.windows = windows
            relayoutAboveNativeRow()
            return
        }
        let previousSelection = sameWindows ? selectedIndex : 0
        hide()
        self.windows = windows
        self.appName = appName
        self.raiseOnRestore = raiseOnRestore
        self.showsPreviews = showsPreviews
        self.aboveNativeRow = aboveNativeRow
        compact = metrics.compact
        cardPitch = metrics.cardPitch
        stripHeight = metrics.height
        compactHeadingWidth = compactHeadingWidth(for: appName)
        selectedIndex = min(previousSelection, windows.count - 1)
        placementScreenID = StripDragHandle.displayID(for: screen)
        var frame = StripPlacement.frameForStrip(
            windowCount: windows.count,
            visibleFrame: screen.visibleFrame,
            savedOffset: StripDragHandle.savedOffset(for: screen),
            cardPitch: cardPitch,
            height: stripHeight,
            bottomInset: metrics.bottomInset,
            chromeWidth: chromeWidth
        )
        frame = fittedOverflowFrame(frame, visibleFrame: screen.visibleFrame,
                                    savedOffset: StripDragHandle.savedOffset(for: screen))
        let width = frame.width
        let newPanel = StripPanel(contentRect: frame,
                                  styleMask: [.borderless, .nonactivatingPanel],
                                  backing: .buffered,
                                  defer: false)
        newPanel.setFrame(frame, display: false)
        newPanel.level = .screenSaver
        newPanel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        newPanel.isOpaque = false
        newPanel.backgroundColor = .clear
        newPanel.hasShadow = true
        newPanel.hidesOnDeactivate = false
        newPanel.becomesKeyOnlyIfNeeded = false

        let appearance = StripAppearance.stripBackground(size: frame.size)
        let background = appearance.content
        let scroll: NSScrollView
        if compact {
            scroll = installCompactContent(on: background, width: width, windows: windows)
        } else {
            scroll = installPreviewContent(on: background, width: width, windows: windows)
        }
        newPanel.contentView = appearance.root
        newPanel.invalidateShadow()

        panel = newPanel
        newPanel.orderFrontRegardless()
        // App Exposé keeps mouse events unless this overlay is key.
        newPanel.makeKey()
        eventTap.start(strip: self, panel: newPanel)
        selectCard(selectedIndex)
        installKeyMonitor()
        scheduleNativeRowRelayout()

        previewScroll = scroll
        if !compact && showsPreviews && WindowPreviewCapture.isAuthorized {
            previewRequests = Dictionary(uniqueKeysWithValues: windows.enumerated().compactMap { index, window in
                guard let frame = window.frame else { return nil }
                return (index, WindowPreviewRequest(index: index,
                                                    processID: window.application.processIdentifier,
                                                    frame: frame, title: window.title))
            })
            scroll.contentView.postsBoundsChangedNotifications = true
            scrollObserver = NotificationCenter.default.addObserver(
                forName: NSView.boundsDidChangeNotification, object: scroll.contentView, queue: .main
            ) { [weak self] _ in self?.queueVisiblePreviews() }
            queueVisiblePreviews()
        }
    }

    private func installPreviewContent(on background: NSView, width: CGFloat, windows: [MinimizedWindow]) -> NSScrollView {
        let dragHandle = StripDragHandle(frame: NSRect(x: 0, y: stripHeight - 46, width: width - 48, height: 46))
        let heading = NSTextField(labelWithString: L10n.format("strip.heading", appName))
        heading.font = .systemFont(ofSize: 13, weight: .semibold)
        heading.textColor = .labelColor
        heading.frame = NSRect(x: 18, y: 12, width: width - 72, height: 20)
        heading.toolTip = L10n.text("strip.drag")
        dragHandle.toolTip = L10n.text("strip.drag")
        dragHandle.addSubview(heading)
        background.addSubview(dragHandle)

        let closeButton = makeCloseButton(frame: NSRect(x: width - 42, y: stripHeight - 38, width: 26, height: 26))
        background.addSubview(closeButton)
        self.closeButton = closeButton
        self.dragHandle = dragHandle

        let availableScrollWidth = width - 32
        let scrollWidth = StripPlacement.overflowViewportWidth(
            available: availableScrollWidth,
            pitch: cardPitch,
            count: windows.count
        )
        let scroll = NSScrollView(frame: NSRect(x: 16, y: 12, width: scrollWidth, height: 150))
        scroll.drawsBackground = false
        scroll.hasHorizontalScroller = CGFloat(windows.count) * cardPitch > scrollWidth + 1
        scroll.hasVerticalScroller = false
        scroll.autohidesScrollers = true
        scroll.scrollerStyle = .overlay
        let rowWidth = max(scrollWidth, CGFloat(windows.count) * cardPitch)
        let row = NSView(frame: NSRect(x: 0, y: 0, width: rowWidth, height: 146))
        let leftInset = max(0, (rowWidth - CGFloat(windows.count) * cardPitch) / 2)
        previewLeftInset = leftInset
        for (index, window) in windows.enumerated() {
            let card = StripAppearance.cardBackground(size: NSSize(width: 208, height: 144))
            card.root.frame.origin = NSPoint(x: leftInset + CGFloat(index) * cardPitch, y: 0)

            let hover = StripCardView(frame: card.content.bounds)
            hover.autoresizingMask = [.width, .height]
            hover.onHover = { [weak self] hovering in
                guard hovering else { return }
                self?.selectCard(index)
            }
            card.content.addSubview(hover)

            let preview = PreviewImageView(frame: NSRect(x: 8, y: 36, width: 192, height: 100))
            preview.image = window.application.icon
            preview.fillsPreview = false
            preview.wantsLayer = true
            preview.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.18).cgColor
            preview.layer?.cornerRadius = 6
            preview.layer?.masksToBounds = true
            card.content.addSubview(preview)
            previewViews[index] = preview

            let title = NSTextField(labelWithString: window.title)
            title.font = .systemFont(ofSize: 11, weight: .medium)
            title.textColor = .labelColor
            title.alignment = .center
            title.lineBreakMode = .byTruncatingMiddle
            // Keep titles above the horizontal scroller that overlays the card bottoms.
            title.frame = NSRect(x: 6, y: 16, width: 196, height: 16)
            card.content.addSubview(title)

            let button = makeRestoreButton(index: index, title: window.title, frame: card.content.bounds)
            card.content.addSubview(button)
            row.addSubview(card.root)
            cardViews[index] = card.root
        }
        scroll.documentView = row
        background.addSubview(scroll)
        if CGFloat(windows.count) * cardPitch > scrollWidth + 1 {
            background.addSubview(overflowFade(frame: NSRect(
                x: scroll.frame.maxX - 28,
                y: scroll.frame.minY,
                width: 28,
                height: scroll.frame.height
            )))
        }
        return scroll
    }

    private func installCompactContent(on background: NSView, width: CGFloat, windows: [MinimizedWindow]) -> NSScrollView {
        let headingWidth = StripPlacement.fittedCompactHeadingWidth(preferred: compactHeadingWidth, stripWidth: width)
        let dragHandle = StripDragHandle(frame: NSRect(x: 0, y: 0, width: headingWidth, height: stripHeight))
        dragHandle.toolTip = L10n.text("strip.drag")
        let heading = NSTextField(labelWithString: L10n.format("strip.heading", appName))
        heading.font = .systemFont(ofSize: 11, weight: .semibold)
        heading.textColor = .labelColor
        heading.lineBreakMode = .byTruncatingTail
        heading.frame = NSRect(x: 12, y: (stripHeight - 16) / 2, width: max(40, headingWidth - 18), height: 16)
        heading.toolTip = L10n.text("strip.drag")
        dragHandle.addSubview(heading)
        background.addSubview(dragHandle)
        self.dragHandle = dragHandle

        let closeButton = makeCloseButton(frame: NSRect(x: width - 36, y: (stripHeight - 24) / 2, width: 24, height: 24))
        background.addSubview(closeButton)
        self.closeButton = closeButton

        let scrollX = headingWidth
        let availableScrollWidth = max(80, width - headingWidth - StripPlacement.compactCloseReserve)
        let scrollWidth = StripPlacement.overflowViewportWidth(
            available: availableScrollWidth,
            pitch: cardPitch,
            count: windows.count
        )
        let scroll = NSScrollView(frame: NSRect(x: scrollX, y: 6, width: scrollWidth, height: stripHeight - 12))
        scroll.drawsBackground = false
        scroll.hasHorizontalScroller = CGFloat(windows.count) * cardPitch > scrollWidth + 1
        scroll.hasVerticalScroller = false
        scroll.autohidesScrollers = true
        scroll.scrollerStyle = .overlay
        let chipHeight = max(28, stripHeight - 16)
        let rowWidth = max(scrollWidth, CGFloat(windows.count) * cardPitch)
        let row = NSView(frame: NSRect(x: 0, y: 0, width: rowWidth, height: chipHeight))
        let leftInset = max(0, (rowWidth - CGFloat(windows.count) * cardPitch) / 2)
        previewLeftInset = leftInset
        for (index, window) in windows.enumerated() {
            let card = StripAppearance.cardBackground(size: NSSize(width: cardPitch - 8, height: chipHeight))
            card.root.frame.origin = NSPoint(x: leftInset + CGFloat(index) * cardPitch, y: 0)

            let hover = StripCardView(frame: card.content.bounds)
            hover.autoresizingMask = [.width, .height]
            hover.onHover = { [weak self] hovering in
                guard hovering else { return }
                self?.selectCard(index)
            }
            card.content.addSubview(hover)

            let icon = NSImageView(frame: NSRect(x: 8, y: (chipHeight - 18) / 2, width: 18, height: 18))
            icon.image = window.application.icon
            icon.imageScaling = .scaleProportionallyUpOrDown
            card.content.addSubview(icon)

            let title = NSTextField(labelWithString: window.title)
            title.font = .systemFont(ofSize: 12, weight: .medium)
            title.textColor = .labelColor
            title.lineBreakMode = .byTruncatingMiddle
            title.frame = NSRect(x: 30, y: (chipHeight - 16) / 2, width: max(40, cardPitch - 42), height: 16)
            card.content.addSubview(title)

            let button = makeRestoreButton(index: index, title: window.title, frame: card.content.bounds)
            card.content.addSubview(button)
            row.addSubview(card.root)
            cardViews[index] = card.root
        }
        scroll.documentView = row
        background.addSubview(scroll)
        if CGFloat(windows.count) * cardPitch > scrollWidth + 1 {
            background.addSubview(overflowFade(frame: NSRect(
                x: scroll.frame.maxX - 22,
                y: scroll.frame.minY,
                width: 22,
                height: scroll.frame.height
            )))
        }
        return scroll
    }

    private func overflowFade(frame: NSRect) -> NSView {
        let fade = OverflowFadeView(frame: frame)
        fade.wantsLayer = true
        let gradient = CAGradientLayer()
        gradient.frame = fade.bounds
        gradient.startPoint = CGPoint(x: 0, y: 0.5)
        gradient.endPoint = CGPoint(x: 1, y: 0.5)
        let fill = NSColor.windowBackgroundColor.withAlphaComponent(0.0)
        let edge = NSColor.windowBackgroundColor.withAlphaComponent(0.72)
        gradient.colors = [fill.cgColor, edge.cgColor]
        fade.layer?.addSublayer(gradient)
        return fade
    }

    private func makeCloseButton(frame: NSRect) -> NSButton {
        let closeButton = StripButton(title: "", target: self, action: #selector(closeClicked))
        closeButton.isBordered = false
        closeButton.image = NSImage(systemSymbolName: "xmark", accessibilityDescription: L10n.text("strip.close"))
        closeButton.imagePosition = .imageOnly
        closeButton.frame = frame
        closeButton.toolTip = L10n.text("strip.close")
        closeButton.contentTintColor = .labelColor
        return closeButton
    }

    private func makeRestoreButton(index: Int, title: String, frame: NSRect) -> NSButton {
        let button = StripButton(frame: frame)
        button.title = ""
        button.isBordered = false
        button.isTransparent = true
        button.lineBreakMode = .byTruncatingMiddle
        button.tag = index
        button.target = self
        button.action = #selector(windowClicked(_:))
        button.toolTip = title
        button.setAccessibilityLabel(L10n.format("strip.restore", title))
        return button
    }

    private func queueVisiblePreviews() {
        guard let scroll = previewScroll, !previewRequests.isEmpty else { return }
        let indices = PreviewViewport.indices(total: windows.count, pitch: cardPitch,
                                              leftInset: previewLeftInset,
                                              visible: scroll.contentView.bounds)
        for index in indices where !requestedPreviews.contains(index) {
            guard let request = previewRequests[index] else { continue }
            requestedPreviews.insert(index)
            previewQueue.append(request)
        }
        if previewQueue.count > 12 {
            for discarded in previewQueue.dropLast(12) { requestedPreviews.remove(discarded.index) }
            previewQueue = Array(previewQueue.suffix(12))
        }
        startNextPreviewBatch()
    }

    private func startNextPreviewBatch() {
        guard previewTask == nil, !previewQueue.isEmpty else { return }
        let batch = Array(previewQueue.prefix(8))
        previewQueue.removeFirst(batch.count)
        let currentGeneration = generation
        previewTask = WindowPreviewCapture.start(requests: batch, onImage: { [weak self] index, image in
            guard let self, self.generation == currentGeneration else { return }
            self.previewViews[index]?.fillsPreview = true
            self.previewViews[index]?.image = NSImage(cgImage: image,
                                                       size: NSSize(width: image.width, height: image.height))
        }, onFinished: { [weak self] in
            guard let self, self.generation == currentGeneration else { return }
            self.previewTask = nil
            self.startNextPreviewBatch()
        })
    }

    func hide() {
        generation += 1
        if let scrollObserver { NotificationCenter.default.removeObserver(scrollObserver) }
        scrollObserver = nil
        if let localKeyMonitor { NSEvent.removeMonitor(localKeyMonitor) }
        localKeyMonitor = nil
        if let globalKeyMonitor { NSEvent.removeMonitor(globalKeyMonitor) }
        globalKeyMonitor = nil
        eventTap.stop()
        endDrag()
        pressedCard = nil
        pressedClose = false
        closeButton = nil
        dragHandle = nil
        previewScroll = nil
        previewTask?.cancel()
        previewTask = nil
        previewRequests = [:]
        previewQueue = []
        requestedPreviews = []
        panel?.close()
        panel = nil
        windows = []
        previewViews = [:]
        cardViews = [:]
        appName = ""
        aboveNativeRow = false
        compact = false
        cardPitch = 216
        stripHeight = 212
        compactHeadingWidth = StripPlacement.compactHeadingMin
        placementScreenID = nil
    }

    private func compactHeadingWidth(for appName: String) -> CGFloat {
        let heading = L10n.format("strip.heading", appName) as NSString
        let font = NSFont.systemFont(ofSize: 11, weight: .semibold)
        let textWidth = heading.size(withAttributes: [.font: font]).width
        return StripPlacement.compactHeadingWidth(textWidth: textWidth)
    }

    private func currentMetrics(for screen: NSScreen, aboveNativeRow: Bool) -> StripPlacement.ExposeStripMetrics {
        // On the desktop, sit closer to the Dock. During App Exposé, stay above
        // the native minimized-window row and below any visible window thumbnails.
        if !aboveNativeRow {
            return StripPlacement.ExposeStripMetrics(
                height: 212, bottomInset: 28, compact: false, cardPitch: 216
            )
        }
        let fallback: CGFloat = {
            if #unavailable(macOS 27.0) { return 176 }
            return 28
        }()
        guard let layout = NativeExposeRow.currentLayout() else {
            return StripPlacement.ExposeStripMetrics(
                height: 212, bottomInset: fallback, compact: false, cardPitch: 216
            )
        }
        let visibleWindows = layout.visibleWindows.filter { $0.intersects(screen.frame) }
        let nativeContentTop = layout.nativeContentTop.flatMap { top -> CGFloat? in
            guard let row = layout.nativeRow, row.intersects(screen.frame) else { return nil }
            return top
        }
        if visibleWindows.isEmpty && nativeContentTop == nil {
            let nativeRow = layout.nativeRow.flatMap { $0.intersects(screen.frame) ? $0 : nil }
            return StripPlacement.ExposeStripMetrics(
                height: 212,
                bottomInset: StripPlacement.bottomInset(
                    clearing: nativeRow,
                    visibleFrame: screen.visibleFrame,
                    fallback: fallback
                ),
                compact: false,
                cardPitch: 216
            )
        }
        return StripPlacement.exposeStripMetrics(
            visibleFrame: screen.visibleFrame,
            visibleWindows: visibleWindows,
            nativeContentTop: nativeContentTop
        )
    }

    private func scheduleNativeRowRelayout() {
        guard aboveNativeRow else { return }
        let currentGeneration = generation
        for delay in [0.12, 0.28, 0.5] as [TimeInterval] {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                guard let self, self.generation == currentGeneration else { return }
                self.relayoutAboveNativeRow()
            }
        }
    }

    private func relayoutAboveNativeRow() {
        guard aboveNativeRow, !dragging, let panel, let screen = placementScreen() else { return }
        guard StripDragHandle.savedOffset(for: screen) == nil else { return }
        let metrics = currentMetrics(for: screen, aboveNativeRow: true)
        if metrics.compact != compact || abs(metrics.height - stripHeight) > 1 {
            show(windows, appName: appName, raiseOnRestore: raiseOnRestore,
                 showsPreviews: showsPreviews, aboveNativeRow: true)
            return
        }
        var frame = StripPlacement.frameForStrip(
            windowCount: windows.count,
            visibleFrame: screen.visibleFrame,
            savedOffset: nil,
            cardPitch: cardPitch,
            height: panel.frame.height,
            bottomInset: metrics.bottomInset,
            chromeWidth: chromeWidth
        )
        frame = fittedOverflowFrame(frame, visibleFrame: screen.visibleFrame, savedOffset: nil)
        if abs(frame.width - panel.frame.width) > 1 {
            show(windows, appName: appName, raiseOnRestore: raiseOnRestore,
                 showsPreviews: showsPreviews, aboveNativeRow: true)
            return
        }
        if abs(frame.minY - panel.frame.minY) > 1 || abs(frame.minX - panel.frame.minX) > 1 {
            panel.setFrame(frame, display: true)
            panel.invalidateShadow()
        }
    }

    private func fittedOverflowFrame(_ frame: CGRect, visibleFrame: CGRect, savedOffset: CGPoint?) -> CGRect {
        let fittedWidth = StripPlacement.fittedOverflowStripWidth(
            proposedWidth: frame.width,
            chromeWidth: chromeWidth,
            pitch: cardPitch,
            count: windows.count
        )
        guard fittedWidth + 1 < frame.width else { return frame }
        var fitted = frame
        fitted.size.width = fittedWidth
        if savedOffset == nil {
            fitted.origin.x = frame.midX - fittedWidth / 2
        }
        let maxOriginX = max(visibleFrame.minX, visibleFrame.maxX - fittedWidth)
        fitted.origin.x = min(max(fitted.origin.x, visibleFrame.minX), maxOriginX)
        return fitted
    }

    private func placementScreen() -> NSScreen? {
        if let placementScreenID {
            return NSScreen.screens.first { StripDragHandle.displayID(for: $0) == placementScreenID }
        }
        return panel?.screen ?? NSScreen.main
    }

    private func installKeyMonitor() {
        localKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, self.handleKey(event) else { return event }
            return nil
        }
        globalKeyMonitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] event in
            _ = self?.handleKey(event)
        }
    }

    @discardableResult
    private func handleKey(_ event: NSEvent) -> Bool {
        guard isVisible else { return false }
        switch event.keyCode {
        case 53:
            closeClicked()
            return true
        case 123:
            selectCard(max(0, selectedIndex - 1))
            return true
        case 124:
            selectCard(min(windows.count - 1, selectedIndex + 1))
            return true
        case 36, 76:
            restore(index: selectedIndex)
            return true
        default:
            return false
        }
    }

    private func selectCard(_ index: Int) {
        guard windows.indices.contains(index) else { return }
        selectedIndex = index
        for (cardIndex, view) in cardViews {
            let selected = cardIndex == index
            view.alphaValue = selected ? 1 : 0.88
            view.wantsLayer = true
            view.layer?.cornerRadius = 9
            view.layer?.borderWidth = selected ? 2 : 0
            view.layer?.borderColor = NSColor.controlAccentColor.withAlphaComponent(0.9).cgColor
        }
        if let scroll = previewScroll, let document = scroll.documentView {
            let target = NSRect(x: previewLeftInset + CGFloat(index) * cardPitch, y: 0,
                                width: max(1, cardPitch - 8), height: document.bounds.height)
            document.scrollToVisible(target)
        }
    }

    @objc private func closeClicked() { hide(); onClose?() }

    @objc private func windowClicked(_ sender: NSButton) {
        restore(index: sender.tag)
    }

    fileprivate func handleMouseDown(at screenPoint: NSPoint) {
        pressedCard = nil
        pressedClose = false
        guard let hit = hitView(at: screenPoint) else {
            beginDrag()
            return
        }
        if ancestor(StripButton.self, from: hit) === closeButton {
            pressedClose = true
            return
        }
        if let button = ancestor(StripButton.self, from: hit) {
            pressedCard = button.tag
            selectCard(button.tag)
            return
        }
        if ancestor(StripDragHandle.self, from: hit) != nil || hit === dragHandle {
            beginDrag()
            return
        }
        beginDrag()
    }

    fileprivate func handleMouseDragged(at screenPoint: NSPoint) {
        _ = screenPoint
        guard dragging else { return }
        moveDrag()
    }

    fileprivate func handleMouseUp(at screenPoint: NSPoint) {
        if dragging {
            endDrag()
            return
        }
        let hit = hitView(at: screenPoint)
        if pressedClose, ancestor(StripButton.self, from: hit) === closeButton {
            pressedClose = false
            closeClicked()
            return
        }
        if let pressedCard,
           let button = ancestor(StripButton.self, from: hit),
           button.tag == pressedCard {
            self.pressedCard = nil
            restore(index: pressedCard)
            return
        }
        pressedCard = nil
        pressedClose = false
    }

    fileprivate func handleHover(at screenPoint: NSPoint) {
        guard !dragging else { return }
        if let button = ancestor(StripButton.self, from: hitView(at: screenPoint)),
           button !== closeButton {
            selectCard(button.tag)
        }
    }

    fileprivate func handleScroll(_ event: CGEvent) {
        guard let scroll = previewScroll, let document = scroll.documentView else { return }
        let dx = event.getDoubleValueField(.scrollWheelEventPointDeltaAxis2)
        let dy = event.getDoubleValueField(.scrollWheelEventPointDeltaAxis1)
        let delta = abs(dx) > abs(dy) ? dx : dy
        var origin = scroll.contentView.bounds.origin
        origin.x = min(max(0, origin.x - CGFloat(delta)),
                       max(0, document.bounds.width - scroll.contentView.bounds.width))
        scroll.contentView.scroll(to: origin)
        scroll.reflectScrolledClipView(scroll.contentView)
    }

    fileprivate func handleTapKey(_ event: CGEvent, isDown: Bool) -> Bool {
        let code = UInt16(event.getIntegerValueField(.keyboardEventKeycode))
        switch code {
        case 53:
            if isDown { closeClicked() }
            // Let Dock also receive Escape so App Exposé closes with the strip.
            return false
        case 123, 124, 36, 76:
            if isDown {
                switch code {
                case 123:
                    selectCard(max(0, selectedIndex - 1))
                case 124:
                    selectCard(min(windows.count - 1, selectedIndex + 1))
                default:
                    restore(index: selectedIndex)
                }
            }
            return true
        default:
            return false
        }
    }

    private func hitView(at screenPoint: NSPoint) -> NSView? {
        guard let panel, let content = panel.contentView else { return nil }
        let windowPoint = panel.convertPoint(fromScreen: screenPoint)
        return content.hitTest(windowPoint)
    }

    private func ancestor<T: NSView>(_ type: T.Type, from view: NSView?) -> T? {
        var current = view
        while let node = current {
            if let match = node as? T { return match }
            current = node.superview
        }
        return nil
    }

    private func beginDrag() {
        guard let panel else { return }
        dragging = true
        didDrag = false
        dragStartMouse = NSEvent.mouseLocation
        dragStartOrigin = panel.frame.origin
        NSCursor.closedHand.push()
    }

    private func moveDrag() {
        guard dragging, let panel, let dragStartMouse, let dragStartOrigin else { return }
        let now = NSEvent.mouseLocation
        let dx = now.x - dragStartMouse.x
        let dy = now.y - dragStartMouse.y
        if hypot(dx, dy) >= 3 { didDrag = true }
        guard didDrag else { return }
        var origin = NSPoint(x: dragStartOrigin.x + dx, y: dragStartOrigin.y + dy)
        if let screen = panel.screen ?? NSScreen.main {
            let visible = screen.visibleFrame
            origin.x = min(max(origin.x, visible.minX), max(visible.minX, visible.maxX - panel.frame.width))
            origin.y = min(max(origin.y, visible.minY), max(visible.minY, visible.maxY - panel.frame.height))
        }
        panel.setFrameOrigin(origin)
    }

    private func endDrag() {
        guard dragging else { return }
        if didDrag, let panel {
            StripDragHandle.saveOrigin(panel.frame.origin, windowFrame: panel.frame)
        }
        dragging = false
        didDrag = false
        dragStartMouse = nil
        dragStartOrigin = nil
        NSCursor.pop()
    }

    private func restore(index: Int) {
        guard windows.indices.contains(index) else { return }
        RestoreTrace.mark("card action")
        let selected = windows[index]
        let shouldRaise = raiseOnRestore
        onRestoreStarted?()
        hide()
        RestoreTrace.mark("panel closed")
        if !shouldRaise { onBeforeAutomaticRestore?() }
        DispatchQueue.main.async { [weak self] in
            RestoreTrace.mark("restore started")
            let restored = AccessibilityWindows.restore(selected, raise: shouldRaise)
            RestoreTrace.mark("restore returned")
            if restored && !shouldRaise { self?.onDeferredRaise?(selected) }
            self?.onRestore?(restored)
        }
    }
}
