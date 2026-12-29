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

        precondition(StripPlacement.targetScreenIndex(screens: screens, mouse: CGPoint(x: 2200, y: 500), fallbackIndex: 0) == 1)
        precondition(StripPlacement.targetScreenIndex(screens: screens, mouse: CGPoint(x: -500, y: 400), fallbackIndex: 0) == 2)
        precondition(StripPlacement.targetScreenIndex(screens: screens, mouse: CGPoint(x: -700, y: -450), fallbackIndex: 0) == 3)
        precondition(StripPlacement.targetScreenIndex(screens: screens, mouse: CGPoint(x: 4288, y: 1440), fallbackIndex: 0) == 1)

        let rightDefault = StripPlacement.frameForStrip(windowCount: 2, visibleFrame: rightDisplay.visibleFrame, savedOffset: nil)
        precondition(rightDefault.minX > rightDisplay.visibleFrame.minX + 500)
        precondition(rightDefault.maxX < rightDisplay.visibleFrame.maxX - 500)

        let draggedOrigin = CGPoint(x: -1700, y: 300)
        let savedOffset = StripPlacement.relativeOffset(for: draggedOrigin, in: leftNegativeDisplay.visibleFrame)
        let restored = StripPlacement.frameForStrip(windowCount: 2, visibleFrame: leftNegativeDisplay.visibleFrame, savedOffset: savedOffset)
        precondition(restored.origin == draggedOrigin)

        let negXYOrigin = CGPoint(x: -1100, y: -600)
        let negXYOffset = StripPlacement.relativeOffset(for: negXYOrigin, in: bottomNegativeDisplay.visibleFrame)
        let restoredNegXY = StripPlacement.frameForStrip(windowCount: 2, visibleFrame: bottomNegativeDisplay.visibleFrame, savedOffset: negXYOffset)
        precondition(restoredNegXY.origin == negXYOrigin)

        let movedWindowFrame = CGRect(x: 2100, y: 200, width: 464, height: 212)
        precondition(StripPlacement.screenIndex(for: movedWindowFrame, in: screens) == 1)

        let narrow = CGRect(x: 0, y: 0, width: 320, height: 600)
        let narrowFrame = StripPlacement.frameForStrip(windowCount: 5, visibleFrame: narrow, savedOffset: CGPoint(x: 900, y: 900))
        precondition(narrowFrame.minX >= narrow.minX && narrowFrame.maxX <= narrow.maxX)
        precondition(narrowFrame.minY >= narrow.minY && narrowFrame.maxY <= narrow.maxY)

        let dockLeft = CGRect(x: 80, y: 0, width: 1648, height: 1080)
        let dockRight = CGRect(x: 0, y: 0, width: 1648, height: 1080)
        let dockBottom = CGRect(x: 0, y: 84, width: 1728, height: 996)
        for vf in [dockLeft, dockRight, dockBottom] {
            let f = StripPlacement.frameForStrip(windowCount: 3, visibleFrame: vf, savedOffset: CGPoint(x: -50, y: -50))
            precondition(f.minX >= vf.minX && f.maxX <= vf.maxX)
            precondition(f.minY >= vf.minY && f.maxY <= vf.maxY)
        }

        let fullScreen = CGRect(x: 0, y: 0, width: 1728, height: 1117)
        let fsFrame = StripPlacement.frameForStrip(windowCount: 2, visibleFrame: fullScreen, savedOffset: nil)
        precondition(fsFrame.minY == 28 && fsFrame.minX > 0 && fsFrame.maxX < fullScreen.maxX)
        let raised = StripPlacement.frameForStrip(windowCount: 2, visibleFrame: fullScreen, savedOffset: nil, bottomInset: 176)
        precondition(raised.minY == 176)
        let nativeRow = CGRect(x: 0, y: 60, width: 1280, height: 190)
        let cleared = StripPlacement.bottomInset(clearing: nativeRow, visibleFrame: CGRect(x: 0, y: 67, width: 1280, height: 703), fallback: 176)
        precondition(cleared == 197)
        let fallbackOnly = StripPlacement.bottomInset(clearing: nil, visibleFrame: fullScreen, fallback: 28)
        precondition(fallbackOnly == 28)

        let exposeVisible = CGRect(x: 0, y: 67, width: 1280, height: 703)
        let safariWindow = CGRect(x: 210, y: 291, width: 860, height: 489)
        let compact = StripPlacement.exposeStripMetrics(
            visibleFrame: exposeVisible,
            visibleWindows: [safariWindow],
            nativeContentTop: 228
        )
        precondition(compact.compact)
        precondition(compact.height <= 48)
        precondition(compact.bottomInset >= 228 - exposeVisible.minY)
        let compactFrame = StripPlacement.frameForStrip(
            windowCount: 2,
            visibleFrame: exposeVisible,
            savedOffset: nil,
            cardPitch: compact.cardPitch,
            height: compact.height,
            bottomInset: compact.bottomInset,
            chromeWidth: 252
        )
        precondition(compactFrame.maxY <= safariWindow.minY)
        precondition(compactFrame.minY >= 228)
        precondition(compactFrame.width >= 2 * compact.cardPitch + 252)

        let textEditHeading = StripPlacement.compactHeadingWidth(textWidth: 162)
        precondition(textEditHeading >= 186)
        let longHeading = StripPlacement.compactHeadingWidth(textWidth: 227)
        precondition(longHeading == 251)
        precondition(StripPlacement.compactChromeWidth(textWidth: 227) == 303)
        precondition(StripPlacement.compactHeadingWidth(textWidth: 400) == StripPlacement.compactHeadingMax)
        let fitted = StripPlacement.fittedCompactHeadingWidth(preferred: 251, stripWidth: 330)
        precondition(fitted <= 330 - StripPlacement.compactCloseReserve - 80)
        precondition(fitted >= StripPlacement.compactHeadingMin)

        let fittingViewport = StripPlacement.overflowViewportWidth(available: 977, pitch: 176, count: 4)
        precondition(fittingViewport == 977)
        let overflowViewport = StripPlacement.overflowViewportWidth(available: 977, pitch: 176, count: 7)
        precondition(overflowViewport < 977)
        precondition(overflowViewport >= 176)
        let visibleCards = overflowViewport / 176
        precondition(visibleCards > CGFloat(Int(visibleCards)))
        let previewOverflow = StripPlacement.overflowViewportWidth(available: 1184, pitch: 216, count: 8)
        precondition(previewOverflow < 1184)
        precondition(previewOverflow.truncatingRemainder(dividingBy: 216) > 1)
        let fittedOverflow = StripPlacement.fittedOverflowStripWidth(
            proposedWidth: 1216, chromeWidth: 239, pitch: 176, count: 7
        )
        precondition(fittedOverflow < 1216)
        precondition(fittedOverflow >= 239 + 176)

        let roomy = StripPlacement.exposeStripMetrics(
            visibleFrame: CGRect(x: 0, y: 0, width: 1728, height: 1117),
            visibleWindows: [CGRect(x: 500, y: 420, width: 700, height: 640)],
            nativeContentTop: nil
        )
        precondition(!roomy.compact)
        precondition(roomy.height == 212)

        let allMinimized = StripPlacement.exposeStripMetrics(
            visibleFrame: exposeVisible,
            visibleWindows: [],
            nativeContentTop: 229
        )
        precondition(!allMinimized.compact)
        precondition(allMinimized.height == 212)

        let zeroFrame = StripPlacement.frameForStrip(windowCount: 0, visibleFrame: primary.visibleFrame, savedOffset: nil)
        let negFrame = StripPlacement.frameForStrip(windowCount: -3, visibleFrame: primary.visibleFrame, savedOffset: nil)
        precondition(zeroFrame.width == 330 && negFrame.width == 330)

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
        let straddle = CGRect(x: 1500, y: 1150, width: 500, height: 200)
        precondition(StripPlacement.screenIndex(for: straddle, in: [retinaPrimary, external1x]) == 1)

        precondition(StripPlacement.targetScreenIndex(screens: screens, mouse: CGPoint(x: CGFloat.nan, y: 100), fallbackIndex: 1) == 1)
        let nanRecovered = StripPlacement.frameForStrip(windowCount: 2, visibleFrame: primary.visibleFrame, savedOffset: CGPoint(x: CGFloat.nan, y: CGFloat.infinity))
        precondition(nanRecovered.minX.isFinite && nanRecovered.minY.isFinite)
        precondition(nanRecovered.minX >= primary.visibleFrame.minX && nanRecovered.maxX <= primary.visibleFrame.maxX)

        print("StripPlacementTests passed")
    }
}
