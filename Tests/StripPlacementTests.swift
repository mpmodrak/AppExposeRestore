import CoreGraphics

@main
struct StripPlacementTests {
    static func main() {
        let primary = ScreenDescriptor(
            id: "1",
            frame: CGRect(x: 0, y: 0, width: 1728, height: 1117),
            visibleFrame: CGRect(x: 0, y: 72, width: 1728, height: 1008)
        )
        let rightDisplay = ScreenDescriptor(
            id: "2",
            frame: CGRect(x: 1728, y: 0, width: 2560, height: 1440),
            visibleFrame: CGRect(x: 1728, y: 0, width: 2560, height: 1415)
        )
        let leftNegativeDisplay = ScreenDescriptor(
            id: "3",
            frame: CGRect(x: -1920, y: 0, width: 1920, height: 1080),
            visibleFrame: CGRect(x: -1920, y: 0, width: 1920, height: 1055)
        )
        let bottomNegativeDisplay = ScreenDescriptor(
            id: "4",
            frame: CGRect(x: -1440, y: -900, width: 1440, height: 900),
            visibleFrame: CGRect(x: -1440, y: -900, width: 1440, height: 875)
        )
        let screens = [primary, rightDisplay, leftNegativeDisplay, bottomNegativeDisplay]

        // 1. Exact containment on secondary display (positive, negative X, and negative X+Y coordinates)
        precondition(StripPlacement.targetScreenIndex(screens: screens, mouse: CGPoint(x: 2200, y: 500), fallbackIndex: 0) == 1)
        precondition(StripPlacement.targetScreenIndex(screens: screens, mouse: CGPoint(x: -500, y: 400), fallbackIndex: 0) == 2)
        precondition(StripPlacement.targetScreenIndex(screens: screens, mouse: CGPoint(x: -700, y: -450), fallbackIndex: 0) == 3)

        // 2. Boundary-inclusive edge / Hot Corner pixel on rightDisplay (exact maxX, maxY)
        precondition(StripPlacement.targetScreenIndex(screens: screens, mouse: CGPoint(x: 4288, y: 1440), fallbackIndex: 0) == 1)

        // 3. Per-display relative offset keeps secondary display centered when only primary has a saved offset
        let rightDefault = StripPlacement.frameForStrip(windowCount: 2, visibleFrame: rightDisplay.visibleFrame, savedOffset: nil)
        precondition(rightDefault.minX > rightDisplay.visibleFrame.minX + 500)
        precondition(rightDefault.maxX < rightDisplay.visibleFrame.maxX - 500)

        // 4. Relative offset on negative X and negative X+Y displays restores to exact same spot
        let draggedOrigin = CGPoint(x: -1700, y: 300)
        let savedOffset = StripPlacement.relativeOffset(for: draggedOrigin, in: leftNegativeDisplay.visibleFrame)
        let restored = StripPlacement.frameForStrip(windowCount: 2, visibleFrame: leftNegativeDisplay.visibleFrame, savedOffset: savedOffset)
        precondition(restored.origin == draggedOrigin)

        let negXYOrigin = CGPoint(x: -1100, y: -600)
        let negXYOffset = StripPlacement.relativeOffset(for: negXYOrigin, in: bottomNegativeDisplay.visibleFrame)
        let restoredNegXY = StripPlacement.frameForStrip(windowCount: 2, visibleFrame: bottomNegativeDisplay.visibleFrame, savedOffset: negXYOffset)
        precondition(restoredNegXY.origin == negXYOrigin)

        // 5. Dragging window across monitors resolves destination display ID
        let movedWindowFrame = CGRect(x: 2100, y: 200, width: 464, height: 212)
        precondition(StripPlacement.screenIndex(for: movedWindowFrame, in: screens) == 1)

        // 6. Clamping never crashes on narrow/portrait display
        let narrow = CGRect(x: 0, y: 0, width: 320, height: 600)
        let narrowFrame = StripPlacement.frameForStrip(windowCount: 5, visibleFrame: narrow, savedOffset: CGPoint(x: 900, y: 900))
        precondition(narrowFrame.minX >= narrow.minX && narrowFrame.maxX <= narrow.maxX)
        precondition(narrowFrame.minY >= narrow.minY && narrowFrame.maxY <= narrow.maxY)

        // 7. Dock on Left, Right, and Bottom: strip stays inside visibleFrame and preserves relative offset
        let dockLeft = CGRect(x: 80, y: 0, width: 1648, height: 1080)
        let dockRight = CGRect(x: 0, y: 0, width: 1648, height: 1080)
        let dockBottom = CGRect(x: 0, y: 84, width: 1728, height: 996)
        for vf in [dockLeft, dockRight, dockBottom] {
            let f = StripPlacement.frameForStrip(windowCount: 3, visibleFrame: vf, savedOffset: CGPoint(x: -50, y: -50))
            precondition(f.minX >= vf.minX && f.maxX <= vf.maxX)
            precondition(f.minY >= vf.minY && f.maxY <= vf.maxY)
        }

        // 8. Full-screen space (visibleFrame == frame, zero menu bar / Dock inset)
        let fullScreen = CGRect(x: 0, y: 0, width: 1728, height: 1117)
        let fsFrame = StripPlacement.frameForStrip(windowCount: 2, visibleFrame: fullScreen, savedOffset: nil)
        precondition(fsFrame.minY == 20 && fsFrame.minX > 0 && fsFrame.maxX < fullScreen.maxX)

        // 9. Zero-window and negative-window inputs remain safe and bounded
        let zeroFrame = StripPlacement.frameForStrip(windowCount: 0, visibleFrame: primary.visibleFrame, savedOffset: nil)
        let negFrame = StripPlacement.frameForStrip(windowCount: -3, visibleFrame: primary.visibleFrame, savedOffset: nil)
        precondition(zeroFrame.width == 330 && negFrame.width == 330)

        // 10. Mixed-DPI vertical-offset seam (2x Retina 1728x1117 beside 1x 2560x1440 offset at y=-180)
        let retinaPrimary = ScreenDescriptor(
            id: "r1",
            frame: CGRect(x: 0, y: 0, width: 1728, height: 1117),
            visibleFrame: CGRect(x: 0, y: 72, width: 1728, height: 1008)
        )
        let external1x = ScreenDescriptor(
            id: "e1",
            frame: CGRect(x: 1728, y: -180, width: 2560, height: 1440),
            visibleFrame: CGRect(x: 1728, y: -180, width: 2560, height: 1415)
        )
        precondition(StripPlacement.targetScreenIndex(screens: [retinaPrimary, external1x], mouse: CGPoint(x: 1729, y: -100), fallbackIndex: 0) == 1)
        // L-shaped dead zone above primary: window straddling into external1x picks largest overlap
        let straddle = CGRect(x: 1500, y: 1150, width: 500, height: 200)
        precondition(StripPlacement.screenIndex(for: straddle, in: [retinaPrimary, external1x]) == 1)

        // 11. Non-finite (NaN/Infinity) mouse or savedOffset falls back safely without crashing
        precondition(StripPlacement.targetScreenIndex(screens: screens, mouse: CGPoint(x: CGFloat.nan, y: 100), fallbackIndex: 1) == 1)
        let nanRecovered = StripPlacement.frameForStrip(windowCount: 2, visibleFrame: primary.visibleFrame, savedOffset: CGPoint(x: CGFloat.nan, y: CGFloat.infinity))
        precondition(nanRecovered.minX.isFinite && nanRecovered.minY.isFinite)
        precondition(nanRecovered.minX >= primary.visibleFrame.minX && nanRecovered.maxX <= primary.visibleFrame.maxX)

        print("StripPlacementTests passed (11 edge-case suites)")
    }
}
