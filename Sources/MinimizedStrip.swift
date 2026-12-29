import AppKit

private final class StripPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

private final class StripDragHandle: NSView {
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
        NSCursor.closedHand.push()
        window.performDrag(with: event)
        NSCursor.pop()
        Self.saveOrigin(window.frame.origin, windowFrame: window.frame)
    }
}

private final class PreviewImageView: NSImageView {
    var fillsPreview = false {
        didSet { needsDisplay = true }
    }

    override var image: NSImage? {
        didSet { needsDisplay = true }
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let image, image.size.width > 0, image.size.height > 0 else {
            super.draw(dirtyRect)
            return
        }
        let scale = fillsPreview
            ? max(bounds.width / image.size.width, bounds.height / image.size.height)
            : min((bounds.width - 28) / image.size.width, (bounds.height - 28) / image.size.height)
        let drawSize = NSSize(width: image.size.width * scale, height: image.size.height * scale)
        let drawRect = NSRect(x: bounds.midX - drawSize.width / 2,
                              y: bounds.midY - drawSize.height / 2,
                              width: drawSize.width,
                              height: drawSize.height)
        NSGraphicsContext.current?.imageInterpolation = .high
        image.draw(in: drawRect, from: .zero, operation: .sourceOver, fraction: 1)
    }
}

private final class StripCardView: NSView {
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
    private weak var previewScroll: NSScrollView?
    private var previewLeftInset: CGFloat = 0
    private var generation = 0
    private var selectedIndex = 0
    private var appName = ""
    private var showsPreviews = false
    var onRestore: ((Bool) -> Void)?
    var onClose: (() -> Void)?
    var onBeforeAutomaticRestore: (() -> Void)?
    var onDeferredRaise: ((MinimizedWindow) -> Void)?

    var isVisible: Bool { panel?.isVisible == true }

    var currentTitles: [String] { windows.map(\.title) }

    static func resetSavedPositions() {
        StripDragHandle.resetSavedPositions()
    }

    func show(_ windows: [MinimizedWindow], appName: String, raiseOnRestore: Bool,
              showsPreviews: Bool) {
        guard !windows.isEmpty else { hide(); return }
        let sameWindows = isVisible && self.windows.map(\.title) == windows.map(\.title)
            && self.appName == appName && self.raiseOnRestore == raiseOnRestore
        if sameWindows {
            self.windows = windows
            return
        }
        hide()
        self.windows = windows
        self.appName = appName
        self.raiseOnRestore = raiseOnRestore
        self.showsPreviews = showsPreviews
        selectedIndex = 0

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
        let cardPitch: CGFloat = 216
        let frame = StripPlacement.frameForStrip(
            windowCount: windows.count,
            visibleFrame: screen.visibleFrame,
            savedOffset: StripDragHandle.savedOffset(for: screen),
            cardPitch: cardPitch,
            height: 212
        )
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
        newPanel.isFloatingPanel = true
        newPanel.becomesKeyOnlyIfNeeded = false

        let appearance = StripAppearance.stripBackground(size: frame.size)
        let background = appearance.content

        let dragHandle = StripDragHandle(frame: NSRect(x: 0, y: 166, width: width - 48, height: 46))
        let heading = NSTextField(labelWithString: L10n.format("strip.heading", appName))
        heading.font = .systemFont(ofSize: 13, weight: .semibold)
        heading.textColor = .secondaryLabelColor
        heading.frame = NSRect(x: 18, y: 12, width: width - 72, height: 20)
        heading.toolTip = L10n.text("strip.drag")
        dragHandle.toolTip = L10n.text("strip.drag")
        dragHandle.addSubview(heading)
        background.addSubview(dragHandle)

        let closeButton = NSButton(title: "", target: self, action: #selector(closeClicked))
        closeButton.isBordered = false
        closeButton.image = NSImage(systemSymbolName: "xmark", accessibilityDescription: L10n.text("strip.close"))
        closeButton.imagePosition = .imageOnly
        closeButton.frame = NSRect(x: width - 42, y: 174, width: 26, height: 26)
        closeButton.toolTip = L10n.text("strip.close")
        background.addSubview(closeButton)

        let scroll = NSScrollView(frame: NSRect(x: 16, y: 12, width: width - 32, height: 150))
        scroll.drawsBackground = false
        scroll.hasHorizontalScroller = CGFloat(windows.count) * cardPitch > width - 32
        scroll.hasVerticalScroller = false
        scroll.autohidesScrollers = true
        let rowWidth = max(width - 32, CGFloat(windows.count) * cardPitch)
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

            let preview = PreviewImageView(frame: NSRect(x: 8, y: 30, width: 192, height: 106))
            preview.image = window.application.icon
            preview.fillsPreview = false
            preview.wantsLayer = true
            preview.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.18).cgColor
            preview.layer?.cornerRadius = 6
            preview.layer?.masksToBounds = true
            card.content.addSubview(preview)
            previewViews[index] = preview

            let title = NSTextField(labelWithString: window.title)
            title.font = .systemFont(ofSize: 11)
            title.alignment = .center
            title.lineBreakMode = .byTruncatingMiddle
            title.frame = NSRect(x: 6, y: 5, width: 196, height: 18)
            card.content.addSubview(title)

            let button = NSButton(frame: card.content.bounds)
            button.title = ""
            button.isBordered = false
            button.isTransparent = true
            button.lineBreakMode = .byTruncatingMiddle
            button.tag = index
            button.target = self
            button.action = #selector(windowClicked(_:))
            _ = button.sendAction(on: .leftMouseDown)
            button.toolTip = window.title
            button.setAccessibilityLabel(L10n.format("strip.restore", window.title))
            card.content.addSubview(button)
            row.addSubview(card.root)
            cardViews[index] = card.root
        }
        scroll.documentView = row
        background.addSubview(scroll)
        newPanel.contentView = appearance.root
        newPanel.invalidateShadow()

        panel = newPanel
        newPanel.orderFrontRegardless()
        selectCard(0)
        installKeyMonitor()

        if showsPreviews && WindowPreviewCapture.isAuthorized {
            previewRequests = Dictionary(uniqueKeysWithValues: windows.enumerated().compactMap { index, window in
                guard let frame = window.frame else { return nil }
                return (index, WindowPreviewRequest(index: index,
                                                    processID: window.application.processIdentifier,
                                                    frame: frame, title: window.title))
            })
            previewScroll = scroll
            scroll.contentView.postsBoundsChangedNotifications = true
            scrollObserver = NotificationCenter.default.addObserver(
                forName: NSView.boundsDidChangeNotification, object: scroll.contentView, queue: .main
            ) { [weak self] _ in self?.queueVisiblePreviews() }
            queueVisiblePreviews()
        }
    }

    private func queueVisiblePreviews() {
        guard let scroll = previewScroll, !previewRequests.isEmpty else { return }
        let indices = PreviewViewport.indices(total: windows.count, pitch: 216,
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
            view.alphaValue = cardIndex == index ? 1 : 0.92
        }
        if let scroll = previewScroll, let document = scroll.documentView {
            let cardPitch: CGFloat = 216
            let target = NSRect(x: previewLeftInset + CGFloat(index) * cardPitch, y: 0,
                                width: 208, height: document.bounds.height)
            document.scrollToVisible(target)
        }
    }

    @objc private func closeClicked() { hide(); onClose?() }

    @objc private func windowClicked(_ sender: NSButton) {
        restore(index: sender.tag)
    }

    private func restore(index: Int) {
        guard windows.indices.contains(index) else { return }
        RestoreTrace.mark("card action")
        let selected = windows[index]
        let shouldRaise = raiseOnRestore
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
