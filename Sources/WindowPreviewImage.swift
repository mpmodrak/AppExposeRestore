import CoreGraphics

enum WindowPreviewImage {
    /// Minimized windows can briefly capture as a flat blank frame. Keep the
    /// app icon in that case instead of replacing it with an empty card.
    static func isUsable(_ image: CGImage) -> Bool {
        guard image.width > 8, image.height > 8,
              let data = image.dataProvider?.data,
              let ptr = CFDataGetBytePtr(data) else { return false }
        let bytesPerPixel = max(image.bitsPerPixel / 8, 1)
        let bytesPerRow = image.bytesPerRow
        let length = CFDataGetLength(data)
        var minLuma = 255
        var maxLuma = 0
        let stepX = max(1, image.width / 24)
        let stepY = max(1, image.height / 16)
        for y in stride(from: 0, to: image.height, by: stepY) {
            for x in stride(from: 0, to: image.width, by: stepX) {
                let offset = y * bytesPerRow + x * bytesPerPixel
                guard offset + 2 < length else { continue }
                let luma = (Int(ptr[offset]) + Int(ptr[offset + 1]) + Int(ptr[offset + 2])) / 3
                minLuma = min(minLuma, luma)
                maxLuma = max(maxLuma, luma)
            }
        }
        return maxLuma - minLuma >= 12
    }
}
