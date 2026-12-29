import Foundation

@main
struct AppPreferencesTests {
    static func main() {
        let suite = "AppExposeRestoreTests.\(UUID().uuidString)"
        guard let defaults = UserDefaults(suiteName: suite) else { fatalError("test defaults unavailable") }
        defer { defaults.removePersistentDomain(forName: suite) }

        let preferences = AppPreferences(defaults: defaults)
        precondition(preferences.automaticDisplay)
        precondition(preferences.showMenuBarIcon)
        precondition(preferences.showPreviews)
        precondition(!preferences.didCompleteSetup)

        preferences.automaticDisplay = false
        preferences.showMenuBarIcon = false
        preferences.showPreviews = false
        preferences.didCompleteSetup = true
        defaults.set(["1": "{10, 20}"], forKey: AppPreferences.Key.stripOffsets)
        defaults.set("{30, 40}", forKey: AppPreferences.Key.stripLegacyOrigin)
        let reloaded = AppPreferences(defaults: defaults)
        precondition(!reloaded.automaticDisplay)
        precondition(!reloaded.showMenuBarIcon)
        precondition(!reloaded.showPreviews)
        precondition(reloaded.didCompleteSetup)
        reloaded.resetStripPosition()
        precondition(defaults.object(forKey: AppPreferences.Key.stripOffsets) == nil)
        precondition(defaults.object(forKey: AppPreferences.Key.stripLegacyOrigin) == nil)
        print("AppPreferencesTests passed")
    }
}
