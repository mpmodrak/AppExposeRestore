# Install App Exposé Restore

These steps are for a Developer ID signed and notarized download of App Exposé Restore 0.6.5. To build from source instead, see [README.md](README.md).

## Why this is not in the Mac App Store

App Exposé Restore is distributed as a direct download. The restore path needs Accessibility control of other apps, which the Mac App Store sandbox does not allow. App Exposé detection also uses undocumented Dock and WindowManager window layers. Those requirements are part of how the app works; the download is signed with a Developer ID certificate and notarized by Apple so Gatekeeper can open it normally.

## Download and install

1. Download `AppExposeRestore-0.6.5.dmg` from the release page.
2. Open the disk image.
3. Drag **App Exposé Restore** onto the **Applications** folder.
4. Eject the disk image.
5. Open **Applications** and launch **App Exposé Restore**.

On first launch, macOS should identify the developer and allow the app to open because the build is notarized. If macOS still blocks it, confirm you downloaded the notarized DMG rather than an ad hoc local build.

The app lives in the menu bar. If the icon is hidden, it remains available from the Dock.

## First launch and permissions

A setup window asks for the permissions the app uses.

### Accessibility (required)

1. In the setup window, choose **Allow Accessibility…**.
2. Open **System Settings → Privacy & Security → Accessibility**.
3. Turn on **App Exposé Restore**.
4. If macOS asks, authenticate with Touch ID or your password.
5. Return to the setup window. Accessibility should show as allowed.

Accessibility lets the app find minimized windows, restore the window you click, read the App Exposé layout, and handle clicks and keys on the restore strip.

### Screen Recording (optional)

Screen Recording is only used for still window previews. Cards show the app icon if you skip it.

1. In the setup window, choose **Allow window previews…**, or use the menu item later.
2. Open **System Settings → Privacy & Security → Screen Recording** (macOS may label this **Screen & System Audio Recording**).
3. Turn on **App Exposé Restore**.
4. If macOS asks you to quit and reopen the app, do that.

The app’s source does not request Input Monitoring. If System Settings also lists Input Monitoring for App Exposé Restore, allow it so the restore strip can receive clicks and keys.

## After an update

macOS ties Accessibility and Screen Recording to the app’s code signature. After you replace the app with a new build:

1. Quit App Exposé Restore.
2. Replace `AppExposeRestore.app` in Applications with the new copy.
3. Launch the new copy.
4. If restore or previews stop working, open **System Settings → Privacy & Security**, turn the permission off and back on for **App Exposé Restore**, then relaunch.

A notarized Developer ID update signed with the same certificate usually keeps the previous grants. A locally rebuilt ad hoc copy often needs the permissions granted again.

## Uninstall

1. Quit App Exposé Restore from its menu.
2. If Open at Login is on, turn it off in Settings first, or remove the login item in **System Settings → General → Login Items**.
3. Move `AppExposeRestore.app` from Applications to the Trash.
4. Optional: remove leftover preferences:

```sh
defaults delete io.builtanyway.AppExposeRestore
```

5. Optional: turn off leftover Accessibility and Screen Recording entries for App Exposé Restore in System Settings.

## Privacy

See [PRIVACY.md](PRIVACY.md) or the linkable [docs/privacy.html](docs/privacy.html) page.
