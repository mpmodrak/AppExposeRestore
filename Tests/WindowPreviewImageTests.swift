import CoreGraphics

@main
struct WindowPreviewImageTests {
    static func main() {
        precondition(!WindowPreviewImage.isUsable(solid(white: 255)))
        precondition(!WindowPreviewImage.isUsable(solid(white: 0)))
        precondition(WindowPreviewImage.isUsable(split()))
        print("window preview image tests passed")
    }

    private static func solid(white: UInt8) -> CGImage {
        image { context in
            context.setFillColor(gray: CGFloat(white) / 255, alpha: 1)
            context.fill(CGRect(x: 0, y: 0, width: 64, height: 40))
        }
    }

    private static func split() -> CGImage {
        image { context in
            context.setFillColor(gray: 1, alpha: 1)
            context.fill(CGRect(x: 0, y: 0, width: 64, height: 40))
            context.setFillColor(gray: 0, alpha: 1)
            context.fill(CGRect(x: 0, y: 0, width: 32, height: 40))
        }
    }

    private static func image(_ draw: (CGContext) -> Void) -> CGImage {
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let context = CGContext(
            data: nil,
            width: 64,
            height: 40,
            bitsPerComponent: 8,
            bytesPerRow: 64 * 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        draw(context)
        return context.makeImage()!
    }
}
