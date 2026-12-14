# Ento for iOS and Mac

Native SwiftUI inventory app (iOS 17+, plus a Mac Catalyst build).

- `EntoCore/` – Swift package with all business logic (stock ledger, folders, lists, filters, workflows, alerts, reports, sync merge) and its unit tests. Run with `swift test`.
- `Ento/` – the SwiftUI app. The Xcode project is generated with XcodeGen: `xcodegen generate`.
- `backend/` – reference copy of the Supabase schema and the `ento-api` edge function (deployed on the `fillsign` project). The app holds no API keys; each install authenticates with its own device id and secret.

CI (`.github/workflows/ios.yml`) runs the unit tests, builds an unsigned `Ento.ipa` for sideloading and an ad-hoc signed `Ento.dmg`, and uploads both as workflow artifacts.

## Sync between devices

- **Live updates:** while the app is open it keeps one request open to `ento-api` (`wait`); the server answers as soon as another device writes, and the app syncs. Changes normally appear within a second or two. A 30-second sync remains as a safety net.
- **Link a device:** a new device chooses *Link Device* on the welcome screen and shows a QR code (valid five minutes, single use). A signed-in device scans it under *More → Team → Link a Device*. The new device then signs in as the same person with the same role; it is not a separate team member.
