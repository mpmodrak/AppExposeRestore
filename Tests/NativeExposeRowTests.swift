import CoreGraphics

@main
struct NativeExposeRowTests {
    static func main() {
        let ax = CGRect(x: 0, y: 550, width: 1280, height: 190)
        let appKit = NativeExposeRow.appKitRect(fromAX: ax, primaryMaxY: 800)
        precondition(appKit == CGRect(x: 0, y: 60, width: 1280, height: 190))
        precondition(NativeExposeRow.isMinimizedList(ax))
        precondition(!NativeExposeRow.isMinimizedList(CGRect(x: 26, y: 743, width: 1228, height: 47)))
        precondition(!NativeExposeRow.isMinimizedList(CGRect(x: 0, y: 0, width: 1280, height: 800)))
        precondition(NativeExposeRow.isVisibleWindow(CGRect(x: 210, y: 20, width: 860, height: 489)))
        precondition(!NativeExposeRow.isVisibleWindow(CGRect(x: 0, y: 571, width: 214, height: 40)))
        print("native expose row tests passed")
    }
}
