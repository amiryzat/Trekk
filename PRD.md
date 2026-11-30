# Product Requirements Document: Money Tracker (working name)

Version 0.1, 29 November 2026

## 1. Summary

A small, on-device iOS app that tracks spending in MYR across Maybank, GXBank, Ryt Bank and Touch 'n Go (TNG). Expenses can be logged manually, through Apple Shortcuts, or by scanning receipts and screenshots.

**Core promise:** totals are accurate. Moving money between the user's own accounts is never counted as spending.

**First user:** the developer. Later: a few TestFlight testers.

## 2. Problem

Manual logging is easy to forget. Automatic logging can give wrong totals when transfers, reloads, refunds or repeated alerts are treated as new expenses.

## 3. Scope

**Version 1:** the basic MVP (dashboard, expense and income tracking, bank/cash/e-wallet/credit-card accounts, internal transfers, custom categories, searchable/filterable/sortable history, monthly budgets, savings goals, analytics, recurring transactions and on-device persistence), plus auto-logging through Shortcuts, automatic categorization, duplicate and transfer detection, review inbox, receipt and screenshot scanning, monthly summary, data export and app lock.

**Not in version 1:** user accounts, backend, cloud sync, web dashboard, Android, bank statement import, Gemma 4 and multiple currencies.

## 4. Platform and stack

| Part | Choice |
|---|---|
| Minimum OS | iOS 27 |
| Language and UI | Swift, SwiftUI |
| Storage | SwiftData, on-device |
| Automation | App Intents with Apple Shortcuts |
| Scanning and OCR | VisionKit, Vision |
| AI (optional) | Foundation Models, on-device only |
| Parsing | Swift Regex, one parser per provider |
| Charts | Swift Charts |
| Tests | Swift Testing |
| Dependencies | No third-party packages |

Xcode is required to build, sign and run. VS Code is the editor.

## 5. Architecture

`Capture -> Sensitive filter -> Parser -> Duplicate and transfer check -> Repository -> UI`

- **Capture:** manual form, App Intent (notification or Wallet), receipt scan, screenshot import.
- All sources produce one shared `TransactionDraft` type.
- **Domain** logic (money, parsing, matching, totals) is plain Swift with no SwiftUI or SwiftData imports.
- Writes from the UI and App Intents go through one repository layer.

Suggested folders: `App/`, `Features/`, `Domain/`, `Data/`, `Capture/Parsers/`, `Intents/`, and a test target with `Fixtures/`.

### Portability

The app is for personal use first. It may later move to Android and public release, so:

- `Domain/` stays free of platform types, so it can be ported to Kotlin or shared later.
- Provider-specific behaviour goes through one lookup, not scattered `switch` statements, so providers can become data later.
- All user-facing text lives in String Catalogs, so Bahasa Malaysia and English can ship.

## 6. Data model

**Account:** `id: UUID`, `name`, `provider` (maybank, gxbank, ryt, tng, cash, creditCard, other), `startingBalanceSen` (integer, default 0), `createdAt`, `updatedAt`.

**Category:** `id: UUID`, `name`, `symbolName`, `colorHex`, `createdAt`, `updatedAt`. Defaults: Food, Groceries, Transport, Bills, Subscriptions, Shopping, Entertainment, Health, Other.

**Budget:** `id: UUID`, optional `categoryID` (nil means the overall monthly budget), `limitSen`, `createdAt`, `updatedAt`.

**Savings goal:** `id: UUID`, `name`, `targetSen`, `savedSen`, `createdAt`, `updatedAt`.

**Recurring transaction:** `id: UUID`, transaction fields needed to create an expense or income, `dayOfMonth`, `nextDueDate`, `isActive`, `createdAt`, `updatedAt`. Due items are recorded when the app opens.

**Transaction:**

| Field | Notes |
|---|---|
| id | UUID |
| type | expense, income, transfer, refund |
| amountSen | Positive integer. RM12.50 = 1250 |
| occurredAt | When the transaction happened |
| accountID | Source account. For income and refund, the receiving account |
| destinationAccountID | Transfers only |
| categoryID | Optional |
| merchant | Optional |
| note | Optional |
| source | manual, notification, wallet, receipt, screenshot |
| status | confirmed, needsReview, discarded |
| reviewReason | Optional |
| providerReference | Optional, only if the provider supplies one |
| linkedTransactionID | Refunds: the original expense |
| createdAt, updatedAt | Timestamps |

A draft may have missing fields. A confirmed transaction must have a type, an amount above zero, a date and an account. A confirmed transfer needs two different accounts. An incomplete review item must be able to exist without a made-up amount.

## 7. Calculation rules

- Only `confirmed` transactions count.
- Monthly spending = expenses minus refunds dated in that month. It can be negative.
- Transfers and reloads count as neither spending nor income.
- Income is shown separately.
- An unlinked refund still reduces spending once confirmed.
- Months use the Asia/Kuala_Lumpur time zone.
- Money is never stored or calculated as `Float` or `Double`.

## 8. Functional requirements

### FR1: Manual tracking (Phase 1)
- Add, edit and delete accounts, categories and transactions.
- An account or category in use cannot be deleted without reassigning its transactions.
- Transaction list grouped by date, with the current month's spending.

**Accept when:** data survives a restart, invalid entries are rejected, and totals follow section 7.

### FR1A: Basic MVP management
- The dashboard shows total balance, current-month income and expenses, and remaining overall budget when configured.
- Accounts cover banks, cash, e-wallets and credit cards.
- Categories can be created with a user-selected icon and colour.
- Transaction history can be searched, date-filtered and sorted newest or oldest.
- The user can set one overall monthly budget and category-specific monthly limits.
- A primary Goals tab combines animated budget progress cards and user-managed savings-goal cards. Category management lives under More.
- Monthly recurring expenses and income are generated as confirmed transactions when Trekk opens and an item is due.
- Spending analytics include a current filtered category breakdown and week/month/year trend.

**Accept when:** a configured budget reports the current month's remaining amount and live progress, a savings goal preserves its target and saved amount, a due recurring item is recorded once, and custom category appearance persists across launches.

### FR2: Auto-logging (Phase 2)
- A "Log Bank Alert" App Intent accepts the app name and notification body. A "Log Expense" App Intent accepts amount, merchant and card name for Wallet (Apple Pay) payments.
- Both intents post a local push notification confirming what was logged.
- It should work without opening the app. Verify locked-phone behaviour on a real device.
- The app bundles signed `.shortcut` automation files (notification trigger and Wallet trigger) and provides setup guides in the More tab.
- Each provider has an isolated parser with its own tests.
- Parser formats come only from real, anonymised samples. **Never guess a format.**

**Accept when:** supported samples parse correctly, unrecognised payment messages create a review item with no invented values, and a confirmation notification appears after each auto-logged transaction.

### FR3: Duplicates and transfers (Phase 3)
- The same provider reference on the same account and transaction type marks a repeat.
- Without a reference, a possible duplicate goes to review. It is never deleted automatically.
- Two sides of a transfer or reload become one transfer. Unclear matches go to review.
- Refunds can be linked to the original expense.

**Accept when:** RM50 moved from Maybank to TNG followed by an RM12 payment shows RM12 spending, and two real RM12 purchases both remain.

### FR4: Review inbox (Phases 2 and 3)
- Show the reason for each item. The user can edit, confirm or discard it.

### FR5: Scanning (Phase 4)
- Scan with VisionKit or import an image, then extract text with Vision.
- Extract merchant, date, total and category using rules, with Foundation Models where available.
- The user must confirm before a scan counts in totals.
- Everything except AI extraction works when Foundation Models is unavailable.

**Accept when:** per-field accuracy is recorded on 30 to 50 real samples, including BM and faded receipts.

### FR6: Summary (Phase 4)
- Monthly spending, income and a spending-by-category chart.

### FR7: Export and lock (Phase 5)
- CSV export and an optional app lock using Face ID with passcode fallback.

### FR8: Auto-categorization (Phase 2)
- Assign a category to each new transaction from its merchant, using the categories the user has already confirmed for that merchant.
- With no history, fall back to keyword rules, then to Other.
- Mark automatic categories as "auto" so the user can see and change them.
- Learn from each confirmed or changed category. Store the learning on-device.
- Flag possible duplicates and errors in the review inbox (FR3 and FR4).

**Accept when:** after the user confirms a merchant's category once, the next transaction from that merchant gets the same category with no input.

## 9. Privacy and security

- No network calls with financial data. No analytics. No Private Cloud Compute or third-party AI in version 1.
- Check for OTP, TAC and verification codes **before** parsing, AI, logging or saving. Discard matches.
- Only recognised payment, transfer, reload or refund messages are parsed. A message that looks financial but is unrecognised creates a review item with only the provider and received time. Ignore everything else.
- Raw notification text may be stored in review items for parser development. It must not appear in logs, exports, or error messages outside the review inbox.
- Do not commit real names, account numbers, reference numbers or unredacted samples.
- Test fixtures must be anonymised. Synthetic fixtures must be labelled as synthetic and cannot prove a provider's real format.

## 10. Milestones

| Phase | Deliverable | Done when |
|---|---|---|
| 0 | Real notification samples and Wallet test | Known which transaction types each provider reports |
| 1 | Core manual tracker | FR1 passes |
| 2 | Auto-logging, TNG first | FR2 passes, one provider at a time |
| 3 | Duplicates and transfers | FR3 passes |
| 4 | Scanning and summary | FR5 and FR6 pass |
| 5 | Daily use and TestFlight | 2+ weeks of use, FR7 passes, no known wrong totals, testers finish setup without help |

TestFlight requires the paid Apple Developer Program.

## 11. Success measures

- No transfer is counted as spending in test cases or daily use.
- Totals match account histories for the tested period, allowing for entries added manually.
- No OTP is stored. Raw notification text is stored only in review items for parser development.

## 12. Open questions

- What does each provider's notification contain?
- Does the notification trigger run reliably when the phone is locked?
- Which of the user's cards work with the Wallet trigger?
- Is Foundation Models available and accurate enough on the test iPhone, including for BM text?
- Sync and backend for several devices or public release: CloudKit or a self-hosted backend? Decide before public release. Not needed for version 1.
- Final app name.
