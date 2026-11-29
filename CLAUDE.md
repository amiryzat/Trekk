# Trekk (MoneyTracker)

On-device iOS expense tracker (MYR). Source of truth: `PRD.md`. Ask before changing the PRD, scope or signing settings.

## Current phase

**Phase 2 is complete.** Phase 3 (duplicates & transfers) has not started.

### What is done

| Phase | Feature | Status |
|-------|---------|--------|
| 1 | Manual CRUD for accounts, categories, transactions | Done |
| 1 | Transaction list grouped by day, monthly spending total | Done |
| 1 | Spending-by-category donut chart (Swift Charts) | Done |
| 1 | Search and date-range filter on transactions | Done |
| 1 | Validation (amount, names, transfers, dates) | Done |
| 1 | Default categories seeded on first launch | Done |
| 2 | `LogTransactionIntent` — bank notification → confirmed transaction | Done |
| 2 | `LogApplePayIntent` — Wallet trigger → confirmed expense | Done |
| 2 | Ryt Bank parser (sent, paid, card, received patterns) | Done |
| 2 | GXBank parser (received pattern) | Done |
| 2 | OTP/TAC filter (discards before any parsing) | Done |
| 2 | Apple Wallet bare-amount duplicate filter | Done |
| 2 | PaymentMethod detection (card, QR, bankTransfer) | Done |
| 2 | Local push notification on successful auto-log | Done |
| 2 | Bundled signed `.shortcut` files (notification + Wallet triggers) | Done |
| 2 | Setup guides in More tab (notification + Apple Pay) | Done |
| 2 | Account `startingBalanceSen` with computed balance display | Done |
| 2 | Review inbox UI (view raw text, convert to transaction, dismiss) | Done |
| 2 | Raw notification text stored on review items | Done |
| 2 | JSONL export of review log for parser development | Done |

### What is NOT done yet

| Phase | Feature | Notes |
|-------|---------|-------|
| 2 | TNG parser | Stub only — no real notification samples yet |
| 2 | Maybank parser | Stub only — no real notification samples yet |
| 3 | Duplicate detection (provider reference matching) | Not started |
| 3 | Transfer detection (two-sided matching) | Not started |
| 3 | Refund linking to original expense | `linkedTransactionID` field exists but unused |
| 4 | Receipt/screenshot scanning (VisionKit + Vision) | Not started |
| 4 | AI extraction (Foundation Models) | Not started |
| 4 | Monthly summary view | Not started |
| 5 | CSV export | Not started |
| 5 | App lock (Face ID + passcode) | Not started |

## Stack

Swift 6.4, SwiftUI, SwiftData, Swift Testing. Minimum iOS 27.0. No third-party packages, no backend, no network calls with financial data.

## Typography

- App text and numeric values use the bundled Montserrat variable font from Google Fonts (`Trekk/Fonts/Montserrat.ttf`). The font is registered at launch in `Theme.registerFonts()` and accessed through `Theme.font(_:weight:)`.
- The app uses regular, medium, semibold, and bold named instances. SF Symbols retain their system icon rendering.
- `Trekk/Fonts/Montserrat-OFL.txt` contains the required SIL Open Font License and copyright notice. Keep it with the font when redistributing the app.
- When adding UI text, use `Theme.font(_:weight:)` so typography stays consistent and scales with its text style.

## Rules

- Money is integer sen (`Int`). Never `Float` or `Double`, including when parsing or formatting input.
- `Domain/` is plain Swift: no `import SwiftUI` or `import SwiftData`. Check: `grep -rnE "import (SwiftUI|SwiftData)" Trekk/Domain` must print nothing.
- All writes go through the repository. References between records are UUIDs; the repository enforces integrity.
- Months and day groups use the Asia/Kuala_Lumpur time zone, not the device zone.
- Only `confirmed` transactions count in totals. Transfers are neither spending nor income.
- Never invent bank or e-wallet notification formats. Parser formats come only from real anonymised samples.
- Raw notification text may be stored in review items for parser development. It must not appear in logs, exports (except the AI review log), or error messages outside the review inbox.
- Never commit or log real financial data, amounts, merchants or secrets. Test data is synthetic and labelled so.
- Check unfamiliar APIs against the installed SDK or Apple docs. If unsure, say so.
- Never weaken or delete tests to make them pass.
- Never claim something works unless it was run. Give the user a manual checklist for what can't be run.
- Commit or push only when asked.

## Commands

Project: `Trekk.xcodeproj` (repo root), scheme `Trekk`, app target `Trekk`, test target `TrekkTests`. Xcode 27 project format is plain JSON (`project.xcproj`); sources are folder-synced, so new `.swift` files under `Trekk/` and `TrekkTests/` join the build automatically.

Simulator: dedicated "Trekk iPhone" (iPhone 18 Pro, iOS 27.2), id `D3C076D7-0323-4B71-B317-B757E9C992E6`.

```
xcodebuild build -project Trekk.xcodeproj -scheme Trekk -destination 'platform=iOS Simulator,id=D3C076D7-0323-4B71-B317-B757E9C992E6'
xcodebuild test  -project Trekk.xcodeproj -scheme Trekk -destination 'platform=iOS Simulator,id=D3C076D7-0323-4B71-B317-B757E9C992E6'
```

Run one suite: add `-only-testing:TrekkTests/<SuiteName>`.

Build settings: iOS only, minimum 27.0, Swift language mode 6, default actor isolation `nonisolated` (so Domain is plain Swift; mark Data repository `@MainActor`; SwiftUI views are main-actor via `View`). Signing untouched (automatic, placeholder bundle ID `com.amiryzat.trekk`).

Physical device: "Amvx" (iPhone 17), UDID `00008150-00021CC836F3C01C`.
```
xcodebuild build -project Trekk.xcodeproj -scheme Trekk -destination 'platform=iOS,id=00008150-00021CC836F3C01C'
xcrun devicectl device install app --device 00008150-00021CC836F3C01C <path-to-.app>
```

## Layout

```
Trekk/
  App/TrekkApp.swift              — entry point, requests notification permission
  Data/
    Persistence.swift             — SwiftData @Model types (AccountModel, CategoryModel, TransactionModel), Store container
    Repository.swift              — single write layer: CRUD, review items, balance, validation
  Domain/                         — plain Swift only (no SwiftUI/SwiftData imports)
    Models.swift                  — value types: Account, Category, Transaction, TransactionDraft, enums (TransactionType, Provider, TransactionSource, TransactionStatus, PaymentMethod)
    Money.swift                   — integer-sen parsing, formatting, validation
    Ledger.swift                  — grouping, filtering, spending calculations, Asia/Kuala_Lumpur calendar
    Validation.swift              — draft validation, name rules
    NotificationFilter.swift      — OTP detection, bare-amount (Wallet duplicate) filter
    NotificationParsing.swift     — provider detection, parser dispatch, RytBankParser, GXBankParser, TNGParser (stub), MaybankParser (stub), PaymentMethodDetector
  Features/
    RootView.swift                — tab bar: Home, Transactions, +, Categories, More
    HomeView.swift                — account carousel, recent transactions, monthly spending
    TransactionsView.swift        — full list with search, date filter, spending-by-category chart
    TransactionFormView.swift     — add/edit transaction form
    AccountsView.swift            — account list with balance, add/edit forms
    CategoriesView.swift          — category list, add/edit forms
    MoreView.swift                — links to Review Inbox, Accounts, notification setup, Apple Pay setup
    ReviewInboxView.swift         — review inbox: list needsReview items, view raw text, convert or dismiss, JSONL export
    NameFormView.swift            — shared name+provider form for accounts/categories
    Theme.swift                   — Obsidian Amber dark theme, shared card/row components
    UserMessage.swift             — error → user-facing message mapping
  Intents/
    LogTransactionIntent.swift    — LogTransactionIntent, LogApplePayIntent, TrekkNotification, TrekkShortcuts
  LogBankAlert.shortcut           — signed shortcut for notification trigger automation
  LogApplePay.shortcut            — signed shortcut for Wallet trigger automation
TrekkTests/
  RepositoryTests.swift           — 22 tests: CRUD, seeding, reassignment, review items, raw text, discard
  NotificationParsingTests.swift  — 23 tests: Ryt Bank, GXBank, parser dispatch, provider detection, bare-amount filter, payment method detection, auto-logging handler
  NotificationFilterTests.swift   — 2 tests: OTP detection
  LedgerTests.swift               — grouping, filtering, spending calculations
  MoneyTests.swift                — parsing, formatting edge cases
  ValidationTests.swift           — draft validation rules
  SmokeTests.swift                — basic sanity checks
```

75 unit tests total across 12 suites. All pass.

## Key design patterns

- **Transaction model**: optional fields allow incomplete review items. Confirmed transactions require type + amount + date + account. Review items can have nil type, amount, etc.
- **Provider parsers**: each bank has its own `parse(_ text:) -> NotificationParseResult` returning `.parsed(...)`, `.skip`, or `.unrecognised`. Parsers are independent and tested individually.
- **Notification flow**: OTP filter → bare-amount filter → provider resolution → parser → confirmed transaction or review item.
- **Review item flow**: unrecognised notification → `addReviewItem(rawText:)` → Review Inbox UI → user converts to transaction (edit form) or dismisses (status → `.discarded`).
- **Balance**: `startingBalanceSen + income + refunds − expenses − outgoing transfers + incoming transfers`.

## Phase 1 decisions (approved defaults)

- Transactions are hard-deleted. `discarded` is used for dismissed review items.
- Refund type is supported; `linkedTransactionID` stays empty until Phase 3.
- Validation: amount > 0 and <= RM 10,000,000.00; names trimmed, non-empty, <= 60 chars, unique ignoring case; transfers need two different accounts; date at most one day ahead.
- Amount input: optional `RM` prefix, optional `,` thousands separators, `.` decimal, at most 2 decimals (reject, never round).
- Schema includes all PRD fields now; draft-only fields are optional in storage.
- Unit tests are Swift Testing (`TrekkTests`). One XCUITest (`TrekkUITests`, XCTest) types into the transaction form; it writes to the app's real store, so run it only on the dedicated simulator "Trekk UITest" (id `5F4FD46D-AA18-44B3-B7AA-51B62F1E85EE`) with `-only-testing:TrekkUITests`.
- Domain is a folder in the app target, not a local package.
- Deleting an in-use account or category, or a transaction a refund links to, is blocked until reassigned.

## Phase 2 decisions (approved defaults)

- `LogTransactionIntent` ("Log Bank Alert"): accepts app name and notification body. Resolves provider, parses, logs confirmed transaction.
- `LogApplePayIntent` ("Log Expense"): accepts amount (string), merchant, card name from Wallet trigger. Parses amount via `Money.parse`, logs as `.wallet` source.
- Both intents post a local `UNNotification` on successful log. Permission requested on app launch.
- Bundled signed `.shortcut` files: `LogBankAlert.shortcut` (notification trigger, `WFNotificationTrigger`) and `LogApplePay.shortcut` (Wallet trigger, `WFWalletTransactionTrigger`).
- `Account.startingBalanceSen` added (default 0). Balance computed as starting + income/refunds − expenses/transfers + incoming transfers.
- Apple Wallet bare-amount notifications (e.g. "RM 11.80") are filtered as duplicates — the bank's own notification carries the full details.
- PaymentMethod enum: `.card` (from "paid at ... using"), `.qr` (from "DuitNow QR"), `.bankTransfer` (from "DuitNow Transfer" / "Instant Transfer" / sent/received patterns).
- Review items store raw notification text. JSONL export available from Review Inbox for parser development.
