# Releasing App Exposé Restore

This is the maintainer guide for a Developer ID signed, hardened-runtime, notarized 0.6.5 download. Do not submit this app to the Mac App Store.

Use your **personal** Apple Developer team. Built Anyway LLC organization enrollment is still pending, so do not wait for an organization Team ID. The bundle identifier is `io.builtanyway.AppExposeRestore` because that reverse-DNS name matches the domain you already control; the signing team can still be your personal team.

Your existing local identity `Apple Development: Michael MoDrak (NFJTL9QM2J)` **cannot** notarize a public download. Create a separate **Developer ID Application** certificate. Confirm the Team ID on [developer.apple.com/account](https://developer.apple.com/account) under Membership details. For a personal team it is often the same 10-character value shown in the certificate name, but pass whatever Membership details shows as `APPLE_TEAM_ID`.

No certificates, API keys, app-specific passwords, or Team IDs belong in git.

## One-time setup

### 1. Create a Developer ID Application certificate

1. Sign in to [developer.apple.com/account](https://developer.apple.com/account) with the Apple Account for your personal team.
2. Open **Certificates, IDs & Profiles → Certificates**.
3. Create a **Developer ID Application** certificate. This is not the Apple Development certificate you already have.
4. Download the `.cer` file and open it so it lands in the login keychain.
5. Confirm the identity is present:

```sh
security find-identity -v -p codesigning
```

You should see a line like:

```text
Developer ID Application: Michael MoDrak (TEAMID)
```

Copy that full identity string. You will pass it as `DEVELOPER_ID_APPLICATION`.

If the private key is missing, the certificate was created on another Mac. Export a `.p12` from that Mac, or create the certificate on the Mac that will sign releases.

### 2. Store notary credentials

Pick one method.

**Keychain profile (simplest on your Mac):**

1. Create an app-specific password at [appleid.apple.com](https://appleid.apple.com).
2. Store it once:

```sh
xcrun notarytool store-credentials "notary-profile" \
  --apple-id "YOUR_APPLE_ID_EMAIL" \
  --team-id "TEAMID" \
  --password "APP_SPECIFIC_PASSWORD"
```

**App Store Connect API key:**

1. In App Store Connect, create a key with **Developer** access.
2. Download the `.p8` file and keep it outside the repository.
3. Note the Key ID and Issuer ID.

### 3. Optional GitHub Actions secrets

The workflow in `.github/workflows/release.yml` runs only when these secrets exist:

| Secret | Value |
| --- | --- |
| `DEVELOPER_ID_APPLICATION` | Full identity string |
| `APPLE_TEAM_ID` | Personal Team ID |
| `MACOS_CERTIFICATE_P12` | Base64 of the Developer ID Application `.p12` |
| `MACOS_CERTIFICATE_PASSWORD` | Password for that `.p12` |
| `APPLE_API_KEY` | Contents of the `.p8` file |
| `APPLE_API_KEY_ID` | API Key ID |
| `APPLE_API_ISSUER` | Issuer UUID |

Alternatively, store `NOTARYTOOL_PROFILE_APPLE_ID` and `NOTARYTOOL_PASSWORD` instead of the API key secrets. Leave the secrets unset if you will notarize only on your Mac.

## Cut the 0.6.5 download on your Mac

From the repository root, on the Mac that holds the Developer ID certificate:

```sh
cd AppExposeRestore
git checkout cursor/launch-ready-app-expose-dc5e
./test.sh

export DEVELOPER_ID_APPLICATION="Developer ID Application: Michael MoDrak (TEAMID)"
export APPLE_TEAM_ID="TEAMID"
export NOTARYTOOL_PROFILE="notary-profile"

./scripts/sign-and-notarize.sh
```

Replace `TEAMID` with the personal Team ID from Membership details, and replace the identity string with the exact name from `security find-identity`.

If you use an API key instead of a keychain profile:

```sh
export DEVELOPER_ID_APPLICATION="Developer ID Application: Michael MoDrak (TEAMID)"
export APPLE_TEAM_ID="TEAMID"
export APPLE_API_KEY_PATH="$HOME/keys/AuthKey_KEYID.p8"
export APPLE_API_KEY_ID="KEYID"
export APPLE_API_ISSUER="xxxxxxxx-xxxx-xxxx-xxxx-xxxxxxxxxxxx"

./scripts/sign-and-notarize.sh
```

The script:

1. Runs `./test.sh`
2. Builds a Release `AppExposeRestore.app`
3. Signs the executable and app with hardened runtime and `AppExposeRestore.entitlements`
4. Packages `dist/AppExposeRestore-0.6.5.dmg` and `dist/AppExposeRestore-0.6.5.zip`
5. Submits both to Apple with `xcrun notarytool submit --wait`
6. Staples the DMG and the app
7. Verifies with `codesign --verify --deep --strict`, `spctl -a -vv`, and `stapler validate`

Successful output ends with the DMG and zip paths. Upload `dist/AppExposeRestore-0.6.5.dmg` as the public download. Keep the zip as a secondary artifact.

## Manual verification

```sh
codesign --verify --deep --strict --verbose=2 dist/AppExposeRestore.app
spctl -a -vv -t exec dist/AppExposeRestore.app
spctl -a -vv -t open --context context:primary-signature dist/AppExposeRestore-0.6.5.dmg
xcrun stapler validate dist/AppExposeRestore.app
xcrun stapler validate dist/AppExposeRestore-0.6.5.dmg
```

After mounting the DMG:

```sh
codesign --verify --deep --strict --verbose=2 "/Volumes/App Exposé Restore/AppExposeRestore.app"
spctl -a -vv -t exec "/Volumes/App Exposé Restore/AppExposeRestore.app"
xcrun stapler validate "/Volumes/App Exposé Restore/AppExposeRestore.app"
```

Gatekeeper should report `accepted` and `source=Notarized Developer ID`.

## Entitlements

Release signing uses an empty entitlements dictionary. The app is **not** sandboxed. Hardened runtime is on. No extra entitlement is required:

- Accessibility and Screen Recording are TCC permissions, not entitlements
- The app does not send Apple Events
- The app makes no network requests
- The app does not load third-party plug-ins

## What this release does not change

Restore behavior, window detection, and permission prompts stay as they are in 0.6.5. Packaging, signing, and documentation are the only release changes.
