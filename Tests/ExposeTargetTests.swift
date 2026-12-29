import AppKit

@main
struct ExposeTargetTests {
    static func main() {
        // Finder can be frontmost with no window while TextEdit is still visible.
        precondition(ExposeTarget.selectedPID(visiblePIDs: [200], fallbackPID: 100) == 100)
        precondition(ExposeTarget.selectedPID(visiblePIDs: [200, 300], fallbackPID: 100) == 100)
        precondition(ExposeTarget.selectedPID(visiblePIDs: [], fallbackPID: 100) == 100)
        // Without a front app, a single visible app is the best remaining guess.
        precondition(ExposeTarget.selectedPID(visiblePIDs: [200], fallbackPID: nil) == 200)
        precondition(ExposeTarget.selectedPID(visiblePIDs: [200, 300], fallbackPID: nil) == 200)
        precondition(ExposeTarget.selectedPID(visiblePIDs: [], fallbackPID: nil) == nil)
        print("expose target tests passed")
    }
}
