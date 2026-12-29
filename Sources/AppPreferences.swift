import Foundation

final class AppPreferences {
    enum Key {
        static let automatic = "automaticDisplay"
        static let menuBarIcon = "showMenuBarIcon"
        static let previews = "showWindowPreviews"
        static let setupComplete = "didCompleteSetup"
        static let stripOffsets = "minimizedStripOffsetsByDisplay"
        static let stripLegacyOrigin = "minimizedStripOrigin"
    }

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        defaults.register(defaults: [
            Key.automatic: true,
            Key.menuBarIcon: true,
            Key.previews: true,
            Key.setupComplete: false
        ])
    }

    var automaticDisplay: Bool {
        get { defaults.bool(forKey: Key.automatic) }
        set { defaults.set(newValue, forKey: Key.automatic) }
    }

    var showMenuBarIcon: Bool {
        get { defaults.bool(forKey: Key.menuBarIcon) }
        set { defaults.set(newValue, forKey: Key.menuBarIcon) }
    }

    var showPreviews: Bool {
        get { defaults.bool(forKey: Key.previews) }
        set { defaults.set(newValue, forKey: Key.previews) }
    }

    var didCompleteSetup: Bool {
        get { defaults.bool(forKey: Key.setupComplete) }
        set { defaults.set(newValue, forKey: Key.setupComplete) }
    }

    func resetStripPosition() {
        defaults.removeObject(forKey: Key.stripOffsets)
        defaults.removeObject(forKey: Key.stripLegacyOrigin)
    }
}
