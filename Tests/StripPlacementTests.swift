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
        let screens = [primary, rightDisplay, leftNegativeDisplay]

        // 1. Exact containment on secondary display (positive and negative coordinates)
        precondition(StripPlacement.targetScreenIndex(screens: screens, mouse: CGPoint(x: 2200, y: 500), fallbackIndex: 0) == 1)
        precondition(StripPlacement.targetScreenIndex(screens: screens, mouse: CGPoint(x: -500, y: 400), fallbackIndex: 0) == 2)

        // 2. Boundary-inclusive edge / Hot Corner pixel on rightDisplay (exact maxX, maxY)
        precondition(StripPlacement.targetScreenIndex(screens: screens, mouse: CGPoint(x: 4288, y: 1440), fallbackIndex: 0) == 1)

        // 3. Per-display relative offset keeps secondary display centered when only primary has a saved offset
        let rightDefault = StripPlacement.frameForStrip(windowCount: 2, visibleFrame: rightDisplay.visibleFrame, savedOffset: nil)
        precondition(rightDefault.minX > rightDisplay.visibleFrame.minX + 500)
        precondition(rightDefault.maxX < rightDisplay.visibleFrame.maxX - 500)

        // 4. Relative offset on negative-coordinate secondary display restores to exact same spot
        let draggedOrigin = CGPoint(x: -1700, y: 300)
        let savedOffset = StripPlacement.relativeOffset(for: draggedOrigin, in: leftNegativeDisplay.visibleFrame)
        let restored = StripPlacement.frameForStrip(windowCount: 2, visibleFrame: leftNegativeDisplay.visibleFrame, savedOffset: savedOffset)
        precondition(restored.origin == draggedOrigin)

        // 5. Dragging window across monitors resolves destination display ID
        let movedWindowFrame = CGRect(x: 2100, y: 200, width: 464, height: 212)
        precondition(StripPlacement.screenIndex(for: movedWindowFrame, in: screens) == 1)

        // 6. Clamping never crashes on narrow/portrait display
        let narrow = CGRect(x: 0, y: 0, width: 320, height: 600)
        let narrowFrame = StripPlacement.frameForStrip(windowCount: 5, visibleFrame: narrow, savedOffset: CGPoint(x: 900, y: 900))
        precondition(narrowFrame.minX >= narrow.minX && narrowFrame.maxX <= narrow.maxX)
        precondition(narrowFrame.minY >= narrow.minY && narrowFrame.maxY <= narrow.maxY)

        print("StripPlacementTests passed")
    }
}
