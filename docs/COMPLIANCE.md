# Store compliance — Ruway

Ruway is 100% on-device: no server, no account, no analytics, no data leaves
the phone. The voice pack ships bundled. Features that touch platform APIs:
microphone (voice cloning), user-picked files (import), the share sheet
(export), and on-device file storage.

## Apple

| Item | Where | Value |
|---|---|---|
| Microphone | `ios/Runner/Info.plist` | `NSMicrophoneUsageDescription` (local-only wording) |
| Export compliance | `Info.plist` | `ITSAppUsesNonExemptEncryption = NO` (only exempt crypto) |
| Privacy manifest | `ios/Runner/PrivacyInfo.xcprivacy` (in Resources phase) | `FileTimestamp` `C617.1`+`3B52.1`, `DiskSpace` `E174.1`; no tracking, no collected data |
| Open `.ruway.json` in Ruway | `Info.plist` | `CFBundleDocumentTypes` + `UTExportedTypeDeclarations` (`com.qallariy.ruway.project`, ext `ruway.json`) |
| Share sheet | — | Needs no plist keys (no `UIFileSharingEnabled`) |
| App Privacy label | App Store Connect | "No, we do not collect data"; a Privacy Policy URL is still required |
| Size | — | ~441 MB voice pack bundled: well under the 4 GB cap; users on cellular see a large-download notice (not a rejection) |

## Google

| Item | Where | Value |
|---|---|---|
| Microphone | `AndroidManifest.xml` | `RECORD_AUDIO` (runtime; requested at point of use) |
| File import/save | — | Storage Access Framework via `file_picker` (no storage permission) |
| Share files | `share_plus` | `FileProvider` + `ACTION_SEND` (handled by the plugin) |
| SDK levels | `android/app/build.gradle.kts` | `compileSdk`/`targetSdk` 36 (Flutter defaults) |
| Bundle | — | Ship an AAB (APK cap 100 MB); the ~441 MB pack exceeds the 100 MB APK cap but the 500 MB base-module cap fits it (Play Asset Delivery is the fallback if it ever exceeds 500 MB) |
| Data safety | Play Console | No collection, no sharing (on-device only); Privacy Policy URL required |

No restricted-permission declaration form is needed for `RECORD_AUDIO`.

## What must stay true

- Nothing is uploaded. Adding any network call is a compliance change (Data
  safety, App Privacy, encryption) — update this file with it.
- If the model ever moves off-bundle (Play Asset Delivery / Apple asset packs),
  the size notes change; the privacy surface does not.
