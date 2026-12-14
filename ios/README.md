# Ento for iOS and Mac

Native SwiftUI inventory app (iOS 17+, plus a Mac Catalyst build).

- `EntoCore/` – Swift package with all business logic (stock ledger, folders, lists, filters, workflows, alerts, reports, sync merge) and its unit tests. Run with `swift test`.
- `Ento/` – the SwiftUI app. The Xcode project is generated with XcodeGen: `xcodegen generate`.
- `backend/` – reference copy of the Supabase schema and the `ento-api` edge function (deployed on the `fillsign` project). The app holds no API keys; each install authenticates with its own device id and secret.

CI (`.github/workflows/ios.yml`) runs the unit tests, builds an unsigned `Ento.ipa` for sideloading and an ad-hoc signed `Ento.dmg`, and uploads both as workflow artifacts.
