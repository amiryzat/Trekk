# Trekk (MoneyTracker)

On-device iOS expense tracker (MYR). Source of truth: `PRD.md`. Ask before changing the PRD, scope or signing settings.

## Current phase

**Phase 1: core manual tracker (FR1) only.** No auto-logging, parsers, scanning, AI, review inbox, duplicate detection, chart, export or app lock.
Work one step at a time: build, run the relevant tests, report real results, stop for review.

## Stack

Swift 6.4, SwiftUI, SwiftData, Swift Testing. Minimum iOS 27.0. No third-party packages, no backend, no network calls with financial data.

## Rules

- Money is integer sen (`Int`). Never `Float` or `Double`, including when parsing or formatting input.
- `Domain/` is plain Swift: no `import SwiftUI` or `import SwiftData`. Check: `grep -rnE "import (SwiftUI|SwiftData)" Trekk/Domain` must print nothing.
- All writes go through the repository. References between records are UUIDs; the repository enforces integrity.
- Months and day groups use the Asia/Kuala_Lumpur time zone, not the device zone.
- Only `confirmed` transactions count in totals. Transfers are neither spending nor income.
- Never invent bank or e-wallet notification formats.
- Never commit or log real financial data, amounts, merchants or secrets. Test data is synthetic and labelled so.
- Check unfamiliar APIs against the installed SDK or Apple docs. If unsure, say so.
- Never weaken or delete tests to make them pass.
- Never claim something works unless it was run. Give the user a manual checklist for what can't be run.
- Commit or push only when asked.

## Phase 1 decisions (approved defaults)

- Transactions are hard-deleted. `discarded` is reserved for the later review inbox.
- Refund type is supported; `linkedTransactionID` stays empty until Phase 3.
- Validation: amount > 0 and <= RM 10,000,000.00; names trimmed, non-empty, <= 60 chars, unique ignoring case; transfers need two different accounts; date at most one day ahead.
- Amount input: optional `RM` prefix, optional `,` thousands separators, `.` decimal, at most 2 decimals (reject, never round).
- Schema includes all PRD fields now; draft-only fields are optional in storage. Phase 1 writes only confirmed manual rows.
- Unit tests are Swift Testing (`TrekkTests`). One XCUITest (`TrekkUITests`, XCTest) types into the transaction form; it writes to the app's real store, so run it only on the dedicated simulator "Trekk UITest" (id `5F4FD46D-AA18-44B3-B7AA-51B62F1E85EE`) with `-only-testing:TrekkUITests`. The UI restart check is manual. `Trekk.xcodeproj/xcshareddata/xcschemes/Trekk.xcscheme` is hand-written so both test targets are in the scheme.
- Domain is a folder in the app target, not a local package.
- Deleting an in-use account or category, or a transaction a refund links to, is blocked until reassigned.

## Commands

Project: `Trekk.xcodeproj` (repo root), scheme `Trekk`, app target `Trekk`, test target `TrekkTests`. Xcode 27 project format is plain JSON (`project.xcproj`); sources are folder-synced, so new `.swift` files under `Trekk/` and `TrekkTests/` join the build automatically.

Simulator: dedicated "Trekk iPhone" (iPhone 18 Pro, iOS 27.2), id `D3C076D7-0323-4B71-B317-B757E9C992E6`. Other listed simulators have no data on disk and fail to boot.

```
xcodebuild build -project Trekk.xcodeproj -scheme Trekk -destination 'platform=iOS Simulator,id=D3C076D7-0323-4B71-B317-B757E9C992E6'
xcodebuild test  -project Trekk.xcodeproj -scheme Trekk -destination 'platform=iOS Simulator,id=D3C076D7-0323-4B71-B317-B757E9C992E6'
```

Run one suite: add `-only-testing:TrekkTests/<SuiteName>`.

Build settings: iOS only, minimum 27.0, Swift language mode 6, default actor isolation `nonisolated` (so Domain is plain Swift; mark Data repository `@MainActor`; SwiftUI views are main-actor via `View`). Signing untouched (automatic, placeholder bundle ID).

## Layout

Under `Trekk/`: `App/`, `Features/`, `Domain/`, `Data/`. Tests under `TrekkTests/`. Phase 2+ folders (`Capture/Parsers/`, `Intents/`) are not created yet.
