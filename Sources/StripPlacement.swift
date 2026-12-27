import CoreGraphics
import Foundation

struct ScreenDescriptor: Equatable {
    let id: String
    let frame: CGRect
    let visibleFrame: CGRect
}

enum StripPlacement {
    static func targetScreenIndex(
        screens: [ScreenDescriptor],
        mouse: CGPoint,
        fallbackIndex: Int?
    ) -> Int? {
        guard !screens.isEmpty else { return nil }
        guard mouse.x.isFinite, mouse.y.isFinite else {
            if let fallbackIndex, screens.indices.contains(fallbackIndex) {
                return fallbackIndex
            }
            return 0
        }
        if let exact = screens.firstIndex(where: { $0.frame.contains(mouse) }) {
            return exact
        }
        if let inclusive = screens.firstIndex(where: { containsInclusive($0.frame, point: mouse) }) {
            return inclusive
        }
        if let nearest = nearestScreenIndex(screens: screens, to: mouse) {
            return nearest
        }
        if let fallbackIndex, screens.indices.contains(fallbackIndex) {
            return fallbackIndex
        }
        return 0
    }

    static func screenIndex(for windowFrame: CGRect, in screens: [ScreenDescriptor]) -> Int? {
        guard !screens.isEmpty else { return nil }
        let center = CGPoint(x: windowFrame.midX, y: windowFrame.midY)
        guard center.x.isFinite, center.y.isFinite else { return 0 }
        if let exact = screens.firstIndex(where: { containsInclusive($0.frame, point: center) }) {
            return exact
        }
        var bestIndex: Int?
        var bestArea: CGFloat = 0
        for (index, screen) in screens.enumerated() {
            let overlap = screen.frame.intersection(windowFrame)
            if !overlap.isNull {
                let area = overlap.width * overlap.height
                if area > bestArea {
                    bestArea = area
                    bestIndex = index
                }
            }
        }
        if let bestIndex { return bestIndex }
        return nearestScreenIndex(screens: screens, to: center)
    }

    static func frameForStrip(
        windowCount: Int,
        visibleFrame: CGRect,
        savedOffset: CGPoint?,
        cardPitch: CGFloat = 216,
        height: CGFloat = 212
    ) -> CGRect {
        let safeCount = max(0, windowCount)
        let maxAllowedWidth = max(1, visibleFrame.width - 64)
        let desiredWidth = max(330, CGFloat(safeCount) * cardPitch + 32)
        let width = min(maxAllowedWidth, desiredWidth)
        let clampedHeight = min(height, max(1, visibleFrame.height))

        let defaultX = visibleFrame.midX - width / 2
        let defaultY = visibleFrame.minY + 20
        var origin = CGPoint(x: defaultX, y: defaultY)

        if let savedOffset, savedOffset.x.isFinite, savedOffset.y.isFinite {
            origin = CGPoint(
                x: visibleFrame.minX + savedOffset.x,
                y: visibleFrame.minY + savedOffset.y
            )
        }

        let maxOriginX = max(visibleFrame.minX, visibleFrame.maxX - width)
        let maxOriginY = max(visibleFrame.minY, visibleFrame.maxY - clampedHeight)
        origin.x = min(max(origin.x, visibleFrame.minX), maxOriginX)
        origin.y = min(max(origin.y, visibleFrame.minY), maxOriginY)
        return CGRect(origin: origin, size: CGSize(width: width, height: clampedHeight))
    }

    static func relativeOffset(for origin: CGPoint, in visibleFrame: CGRect) -> CGPoint {
        CGPoint(x: origin.x - visibleFrame.minX, y: origin.y - visibleFrame.minY)
    }

    private static func containsInclusive(_ rect: CGRect, point: CGPoint) -> Bool {
        point.x >= rect.minX && point.x <= rect.maxX &&
        point.y >= rect.minY && point.y <= rect.maxY
    }

    private static func nearestScreenIndex(screens: [ScreenDescriptor], to point: CGPoint) -> Int? {
        var bestIndex: Int?
        var bestDistanceSquared = CGFloat.greatestFiniteMagnitude
        for (index, screen) in screens.enumerated() {
            let clampedX = min(max(point.x, screen.frame.minX), screen.frame.maxX)
            let clampedY = min(max(point.y, screen.frame.minY), screen.frame.maxY)
            let dx = point.x - clampedX
            let dy = point.y - clampedY
            let distSq = dx * dx + dy * dy
            if distSq < bestDistanceSquared {
                bestDistanceSquared = distSq
                bestIndex = index
            }
        }
        return bestIndex
    }
}
