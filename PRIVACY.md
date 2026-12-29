# Privacy Policy

**App Exposé Restore**  
Bundle identifier: `io.builtanyway.AppExposeRestore`  
Effective date: 29 December 2026

This policy describes App Exposé Restore 0.6.5 as built from this repository. It covers the Mac app itself. It does not cover GitHub, Apple, or any website you use to download the app.

A linkable copy of this policy is in [docs/privacy.html](docs/privacy.html).

## Who is responsible

App Exposé Restore is distributed by Michael MoDrak. Contact: [mo@builtanyway.io](mailto:mo@builtanyway.io), or open an issue at [github.com/mpmodrak/AppExposeRestore](https://github.com/mpmodrak/AppExposeRestore).

## What the app does

The app watches for macOS App Exposé, lists minimized windows of the relevant app, and restores the window you choose. Optional still previews of those windows can appear on the restore cards.

## Permissions

| Permission | Required? | Why the app asks |
| --- | --- | --- |
| Accessibility | Yes | Find minimized windows, restore and raise the window you choose, read Dock’s App Exposé layout on macOS 26, receive mouse and keyboard input while the restore strip is visible, and send Escape so App Exposé can close. |
| Screen Recording | No | Capture a still image of a minimized window for its card. If you decline, cards show the app icon. |

macOS stores these grants in System Settings → Privacy & Security. The app does not receive a password or Apple Account token for them.

The current source asks for Accessibility and Screen Recording. It does not call Input Monitoring APIs. If a future macOS version also lists Input Monitoring for this app, that prompt would come from the system because the restore strip uses a session event tap.

## Data the app uses in memory

While it runs, the app may read:

- App names, process identifiers, and bundle identifiers of running apps
- Window titles, sizes, positions, minimized state, and window identifiers
- Still preview images of minimized windows, when Screen Recording is allowed and previews are turned on
- Mouse and keyboard events while the restore strip is visible
- Display identifiers and frames, so each display can remember the strip position

Window titles and preview images stay in memory. The app does not write them to disk and does not send them anywhere.

## Data stored on this Mac

The app stores only preferences in macOS `UserDefaults` for `io.builtanyway.AppExposeRestore`:

| Key | What it stores |
| --- | --- |
| `automaticDisplay` | Whether the strip appears automatically in App Exposé |
| `showMenuBarIcon` | Whether the menu bar icon is shown |
| `showWindowPreviews` | Whether content previews are enabled |
| `didCompleteSetup` | Whether first-run setup was finished |
| `minimizedStripOffsetsByDisplay` | Strip position on each display |
| `minimizedStripOrigin` | Older single-position value, still read if present |

macOS may also remember the menu bar item under the autosave name `AppExposeRestore.MainMenu`. If you turn on Open at Login, macOS records that login item through `SMAppService`. That registration stays on this Mac.

Uninstalling the app does not automatically delete these preferences. See [INSTALL.md](INSTALL.md).

## Diagnostics

The app writes timing markers to the macOS unified log under subsystem `io.builtanyway.AppExposeRestore`. Those messages contain phase names, counts, image dimensions, and Accessibility error codes. They do not contain window titles or preview images. Unified logs stay on this Mac unless you export them yourself.

## Network, analytics, and crash reporting

The app source contains no network requests, analytics, advertising, tracking, or crash-reporting SDK. It has no third-party libraries. It does not create an account and does not contact a server operated by the developer.

This is a statement about the current source. macOS itself may still use the network for unrelated system services.

## Children

The app is a local Mac utility. It does not collect personal information from anyone, including children.

## Changes

If a later version changes what the app stores or transmits, this policy will be updated with that version.

## macOS App Store

This app is not offered through the Mac App Store. See [INSTALL.md](INSTALL.md) for the reason.
