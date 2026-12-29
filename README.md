# App Exposé Restore

App Exposé Restore brings minimized windows back into **App Exposé**. Open App Exposé with your existing Control–Down Arrow shortcut or trackpad gesture, then click a card to restore a minimized window. Cards can show a still preview of the window's contents. Finder windows are supported.

This is an independent workaround for the missing minimized-window row in macOS 27. On macOS 26 the strip sits above the native minimized-window row without covering it, including when every window of the front app is minimized. If App Exposé leaves only a slim gap above that native row, the strip switches to a compact restore bar so the visible windows stay fully usable. It does not modify macOS or replace your App Exposé shortcut. Detection relies on undocumented Dock and WindowManager window layers, so a macOS update may require an app update.

## Screenshots

These macOS 27 App Exposé screenshots use neutral Script Editor windows. The same window is minimized in both comparison images; only the app's automatic display setting changes.

| Automatic display off | Automatic display on |
| --- | --- |
| ![App Exposé showing the visible demo window but no minimized-window card](docs/screenshots/before.png) | ![App Exposé with a preview card for the minimized demo window](docs/screenshots/after.png) |

With several minimized demo windows, the row expands and scrolls horizontally:

![App Exposé with nine minimized Script Editor windows in a horizontal preview row](docs/screenshots/multiple-windows.png)

## Build it yourself

Supported on macOS 26 and macOS 27. Building requires a full installation of Xcode 27 or later. There are no external packages, services, or build accounts.

```sh
git clone https://github.com/mpmodrak/AppExposeRestore.git
cd AppExposeRestore
./test.sh
./build.sh
```

`build.sh` creates `../AppExposeRestore.zip`, outside the repository. Open the ZIP, move `AppExposeRestore.app` to your Applications folder, and launch it. On first use, grant the macOS permissions described below. To update the app, quit it and replace the old app bundle with the newly built one.

The build script signs the app ad hoc by default, so building it on your own Mac needs no Apple Developer account or certificate. Rebuilding with a different signature can make macOS ask for Accessibility or Screen Recording access again. For repeat local builds, you can use your own Keychain signing identity:

```sh
APP_EXPOSE_SIGNING_IDENTITY="Your local code-signing identity" ./build.sh
```

A public download is a Developer ID signed, hardened-runtime, notarized DMG. It is not distributed through the Mac App Store: restore needs Accessibility control of other apps, which the store sandbox does not allow, and App Exposé detection uses undocumented Dock and WindowManager window layers. Install steps for that download are in [INSTALL.md](INSTALL.md). Maintainer signing and notarization steps are in [RELEASING.md](RELEASING.md). The privacy policy is in [PRIVACY.md](PRIVACY.md) and [docs/privacy.html](docs/privacy.html).

The Git history starts with the 0.4.0 source release after private development; it does not claim to include every earlier development step. The shipping bundle identifier is `io.builtanyway.AppExposeRestore`. Version 0.6.5 is `CFBundleShortVersionString` 0.6.5 and `CFBundleVersion` 16.

## Permissions

| Permission | Why it is needed |
| --- | --- |
| Accessibility | Find minimized windows and restore the selected window. |
| Screen Recording | Show a still image of a minimized window in its card. This is optional; cards show the app icon when permission or an unambiguous image is unavailable. |

The app links to the relevant macOS settings. Its source contains no network requests, analytics, or external dependencies. Window titles and preview images are used in memory and are not saved or transmitted by the app. Only preferences are persisted through macOS `UserDefaults`; diagnostic logs contain timing phases, counts, dimensions, and error codes, without titles or images. This is a description of the current source, not a network restriction enforced by macOS. Review the source before granting Accessibility and Screen Recording access. The full policy is in [PRIVACY.md](PRIVACY.md).

## Controls and languages

On first launch, a setup window asks for Accessibility and, optionally, Screen Recording. After granting Screen Recording, quit and reopen the app if macOS asks. The menu and Settings window let you turn automatic display, the menu bar icon, content previews, and Open at Login on or off. With the menu bar icon hidden, the app stays accessible from the Dock. Drag the strip heading to move it; each display remembers its own position. Arrow keys select a window, Return restores it, and Escape closes the strip. If more windows are minimized than fit, scroll the row sideways or keep using the arrow keys. The cards use a fixed Clear Liquid Glass appearance; these settings do not change their glass style.

English and German are included. macOS chooses the language from your preferred app languages.

If you use Thaw and the menu bar icon disappears, open Thaw Settings → Menu Bar Layout. Move **App Exposé Restore** from Hidden or Always Hidden into Visible. Thaw can initially place new status items in Hidden. The app uses a stable status-item name so macOS can persist its visibility preference; Thaw manages the section separately.

## Limitations and testing

- The app is designed for macOS 27, where App Exposé no longer shows minimized windows. macOS 26 is also supported; the strip is placed above the native minimized-window row, and uses a compact bar when that gap is too small for preview cards. Other versions may expose windows differently.
- Previews are still images, not live streams. If a preview cannot be matched safely to its window, the card keeps the app icon.
- Some apps expose minimized windows through Accessibility children instead of their ordinary window list. Both are checked, but a window hidden from both cannot be shown.

`./test.sh` checks Exposé detection, Exposé target selection, native minimized-row placement, window enumeration, preview matching, blank preview rejection, preferences, strip placement, rendering, and localization. For a manual check, open two windows in one app, minimize one, open App Exposé, and click the added card. Mission Control should not show the added row. If every window of the front app is minimized, the strip still uses that app, even when another app still has a window on screen.

The app icon is generated from `Tools/GenerateAppIcon.swift`. To regenerate `Resources/AppIcon.icns`, compile the generator with Xcode's Swift compiler, run it with a temporary `.iconset` directory, then convert that directory with `iconutil -c icns`.

## License

MIT — see [LICENSE](LICENSE). App Exposé Restore is not affiliated with Apple.
