# Product Requirements Document: Money Tracker (working name)

Version 0.3, 25 December 2026 (0.1: 29 November 2026; 0.2, 12 December: Loans & BNPL, the cash forecast and the optional on-device AI explainer; 0.3: the Android app, backup and sync, profile, planning, people, reports and the logo)

## 1. Summary

A small, on-device app for iPhone and Android that tracks spending in MYR across Maybank, GXBank, Ryt Bank, AEON Bank and Touch 'n Go (TNG). Expenses can be logged manually, through Apple Shortcuts, or by scanning receipts and screenshots.

**Core promise:** totals are accurate. Moving money between the user's own accounts is never counted as spending.

**First user:** the developer. Later: a few TestFlight testers.

## 2. Problem

Manual logging is easy to forget. Automatic logging can give wrong totals when transfers, reloads, refunds or repeated alerts are treated as new expenses.

## 3. Scope

**Version 1:** the basic MVP (dashboard, expense and income tracking, bank/cash/e-wallet/credit-card accounts, internal transfers, custom categories, searchable/filterable/sortable history, monthly budgets, savings goals, analytics, recurring transactions and on-device persistence), plus auto-logging through Shortcuts, automatic categorization, duplicate and transfer detection, review inbox, receipt and screenshot scanning, monthly summary, data export and app lock. Also Loans & BNPL (FR9): PayLater and loan plans, running balances, Bills checklist integration, a cash forecast (FR10).

**Backup and sync (FR11).** Trekk needs an account. Everything is on the phone first, copied to the user's account and kept the same on all their phones. Without a connection, or when a login expires, a phone that was signed in keeps working. The first page offers Sign in with Google, Sign in with email or username, and Sign up. See [database setup](supabase/README.md).

**Planning, people and reports (FR13 to FR16)** were added in build 76. Spending Activity derives its net total and included dates from the Statistics filters. Every period uses numberless week columns. Short periods show a centred five-month context with square tiles and disabled surrounding dates. Narrow annual overviews keep both bands visible, with blank padding outside a selected calendar year. Only included dates contribute to colour intensity and 3D heights. Tap or scrub to see a day’s exact spending and transaction count, or open filtered Transactions.

**Look and feel.** The logo is one shape, black on white or white on black. The iPhone icon follows the home screen's style (Default, Dark, Clear, Tinted) and Android has a themed icon. Everything that can be tapped reacts to the touch at once, moving cards can be caught, a payment that is added or deleted moves the chart, the amounts and the list together, and the iPhone app follows Reduce Motion. Each account has a card with its bank's logo, or an icon, and a design the user picks. A card can hold the account's bank QR: a button turns it over to show the QR, which can be shared as a picture with the bank, the name and an optional account number, on a card design or the user's own photo. The photo, its framing and the blur are the same on all the user's phones. Balances can be hidden. In More, the profile card is visually distinct from the settings groups and opens the user’s profile. Supporting notes below form controls use a smaller caption style that follows the system text size. An expanded account card slides back into its slot behind the cards below it as the wallet folds.

**Not in version 1:** web dashboard, Gemma 4, multiple currencies, tax, business mode and shared households.

**Android:** a separate app in `Android/` with the same screens and features as the iPhone app. Both show the same data when they use the same login. It reads notifications from bank apps the user links, with the same rules as FR2 and FR3 (OTPs discarded, unknown formats to review, own transfers paired). It has no Apple Pay trigger. Its on-device AI is Gemini Nano, on phones that have it.

## 4. Platform and stack

| Part | Choice |
|---|---|
| Minimum OS | iOS 27 |
| Language and UI | Swift, SwiftUI |
| Storage | SwiftData, on-device |
| Automation | App Intents with Apple Shortcuts |
| Scanning and OCR | VisionKit, Vision |
| AI (optional) | On-device only: Foundation Models on iPhone, Gemini Nano (ML Kit GenAI) on Android |
| Parsing | Swift Regex, one parser per provider |
| Charts | Swift Charts |
| Tests | Swift Testing |
| Sync | Supabase (Postgres, Google login) over plain HTTPS |
| Dependencies | No third-party packages on iPhone. Android uses ML Kit for receipt text, QR codes and on-device AI, on the phone only |

Xcode is required to build, sign and run. VS Code is the editor.

## 5. Architecture

`Capture -> Sensitive filter -> Parser -> Duplicate and transfer check -> Repository -> UI`

- **Capture:** manual form, App Intent (notification or Wallet), receipt scan, screenshot import.
- All sources produce one shared `TransactionDraft` type.
- **Domain** logic (money, parsing, matching, totals) is plain Swift with no SwiftUI or SwiftData imports.
- Writes from the UI and App Intents go through one repository layer.

Suggested folders: `App/`, `Features/`, `Domain/`, `Data/`, `Capture/Parsers/`, `Intents/`, and a test target with `Fixtures/`.

### Portability

The app is for personal use first. It also runs on Android and may later go public, so:

- `Domain/` stays free of platform types, so the Kotlin port in `Android/` stays a direct copy.
- Provider-specific behaviour goes through one lookup, not scattered `switch` statements, so providers can become data later.
- All user-facing text lives in String Catalogs, so Bahasa Malaysia and English can ship.

## 6. Data model

**Account:** `id: UUID`, `name`, `provider` (maybank, gxbank, ryt, tng, cash, creditCard, other), `startingBalanceSen` (integer, default 0), `createdAt`, `updatedAt`. The saved card order in `extra.order` is the default for account selectors. Eligibility is determined by the feature, and unplaced accounts follow in name order.

**Category:** `id: UUID`, `name`, `symbolName`, `colorHex`, `createdAt`, `updatedAt`. Defaults, most with subcategories: Food, Groceries, Transport, Shopping, Bills, Home, Subscriptions, Life & Entertainment, Family, Finance, Income, Other. Existing data gets the newer ones once, and its Health, Personal Care, Entertainment, Travel, Education and Gifts & Donations become Life & Entertainment. Default subcategories that said nearly the same are one; entries with an old one show the one it became.

**Budget:** `id: UUID`, optional `categoryID` (nil means the overall budget), `limitSen`, `createdAt`, `updatedAt`.

Budget alerts use event titles when spending reaches 80%, reaches the limit, or exceeds it. Each alert names the budget in its body and opens that budget. A refund keeps the warnings already delivered for the cycle. Deleting or reclassifying spending can rearm a warning. Changing a limit sets a new baseline.

The system notice for a new build opens Trekk normally. At the first available visit to Home after an upgrade, What's New presents the current and previously unseen releases for this platform. Continue acknowledges the build on this device. More → What's New lists earlier releases.

**Savings goal:** `id: UUID`, `name`, `targetSen`, `savedSen`, `createdAt`, `updatedAt`.

**Profile** (one per user): optional `username` and `picture` (320 px JPEG, cropped by the user), `createdAt`, `updatedAt`.

**Recurring transaction:** `id: UUID`, transaction fields needed to create an expense or income, `dayOfMonth`, `nextDueDate`, `isActive`, `createdAt`, `updatedAt`. Due items are recorded when the app opens.

**PayLater account** (same id as an `Account` with provider `paylater`): `provider` (SPayLater, TikTok PayLater, Atome, Grab PayLater, Lazada PayLater, Boost PayFlex, other lender), optional `creditLimitSen` and `availableLimitSen` with `limitsUpdatedAt` (entered by the user, never live), `billingDay`, `dueDay`, reminder settings, `isRunningBalance` (postpaid line whose bill changes monthly), optional cover image.

**PayLater plan:** `id: UUID`, `accountID`, `item`, optional `merchant`, `purchaseDate`, `originalPriceSen`, `discountSen`, `downPaymentSen` (+ paying account), `tenure`, fees and tax, amount method (exact instalments, lender's confirmed total, or estimate), the rule id and rates used for an estimate (kept even if the rule changes), the agreed `schedule` (number, due date, amount), `adjustments` (refund, cancellation, fee correction), `paidFromAccountID`, `paidBeforeCount` (paid before tracking, no transactions), optional `quantity` of identical orders (all amounts are for all of them), `tracksInBills`, payment mode (automatically, when ticked, reminder only), reminder-only ticks, optional cover image. A running balance's monthly bill is a one-instalment plan.

**Transaction (addition):** optional `payLaterPurchaseID` and `payLaterInstalment` mark a payment made for a plan. `extra.plans` lists the instalments (plan, number, share) that one payment to a lender covered; an empty list means the user said it isn't for them.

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

**Extra fields:** accounts, categories, budgets, goals, recurring items, subscriptions and transactions carry an optional JSON `extra` (card order, subcategories, budget length, goal deadline, repeat cycle, item lines, left out of spending).

**Item:** `id: UUID`, `kind` and JSON `data`. Kinds: template, saved filter, debt, legacy split, sharedBill, billPayment, asset, budget order, renewal (when the iPhone app stops opening). Older stores may still hold trip and reminder items, which are not read.

## 7. Calculation rules

- Only `confirmed` transactions count.
- Monthly spending = expenses minus refunds dated in that month. It can be negative.
- Transfers and reloads count as neither spending nor income. Neither do money lent, borrowed or paid back, or payments the user leaves out.
- Income is shown separately.
- An unlinked refund still reduces spending once confirmed.
- Months use the Asia/Kuala_Lumpur time zone.
- Money is never stored or calculated as `Float` or `Double`. Reducing-balance estimates use Decimal and round half up to the sen; instalments always sum to the plan total (the last instalment carries leftover sen).
- **BNPL is counted when paid.** Adding a PayLater plan is not spending. Each instalment payment is an expense from the paying account in the plan's category; a down payment is an expense on the purchase date. Refunds, cancellations and fee corrections change what is owed, not past spending.
- One payment to a lender for several instalments stays one expense and clears each of them for its share. It is linked without asking only when the bank's text names the lender and the amount is exactly what was due; expenses recorded by earlier ticks of those instalments are then removed. Trekk then says which instalments it marked as paid, with Undo.
- PayLater debt = unpaid instalments. Payments clear the instalment they were made for, then the oldest unpaid instalment on that provider. Possible late charges are warnings until the user confirms them.
- Credit and PayLater limits are never treated as money the user has.

## 8. Functional requirements

### FR1: Manual tracking (Phase 1)
- Add, edit and delete accounts, categories and transactions.
- An account or category in use cannot be deleted without reassigning its transactions.
- Transaction list grouped by date, with the current month's spending.
- The user has full control of a transaction's details. Trekk never shows a merchant or note they removed, or another word in its place.
- While typing a merchant or note, earlier ones are offered. Picking one fills in that field only.
- Names a bank, Apple Pay or a file gives are tidied for display: the user's own name for it, else a verified brand with its branch, else a person's own names (Malay, Indian and Chinese customs), else title case, else the text as it came. The original is kept and searchable, but not shown in the form. Names the user typed never change.
- Renaming a detected payment teaches Trekk that name for every payment of the same merchant or person, on all phones of the account and nobody else's. Learned names can be changed, deleted or reset. Two people or companies whose tidied names look alike stay apart.
- Number fields accept only numbers, typed or pasted.

**Accept when:** data survives a restart, invalid entries are rejected, and totals follow section 7.

### FR1A: Basic MVP management
- The dashboard shows the accounts as cards in the order the user chooses, spending this week, month or year with its change against the period before, and remaining overall budget when configured.
- Accounts List uses compact rows with account balances and monthly activity.
- Home and Accounts cards use compact logos and supporting text so the balance stays prominent. The account editor previews the Accounts card.
- Accounts cover banks, cash, e-wallets and credit cards. Recognised PayLater accounts show their linked provider logo unless the user chose an account icon.
- Categories can be created with a user-selected icon and colour. Until one is chosen, both follow the name.
- The Categories overview shows each category's icon and name; its subcategories remain editable inside the category.
- A category is chosen from a grid of coloured icons, with a search that also finds subcategories. A payment sits in a main category or in one of its subcategories, and always counts once in the main category's totals and budgets. Subcategories can be added, renamed, given an icon and removed; entries keep a removed one.
- Payment methods have the same icon everywhere.
- Every list of payments can be swiped to the left to delete one.
- Spending previews three recipient groups and provides a searchable, sortable ranking with transaction drill-down in the same reporting scope.
- Transaction history can be searched by every detail of a payment (shop, note, category and subcategory, account and bank, kind, payment method, items, amount, date and time), filtered by type, account, category, amount and dates in any combination, and sorted newest, oldest, highest or lowest.
- The user can set one overall monthly budget and category-specific monthly limits.
- The Goals tab has one budget card and user-managed savings-goal cards. The budget card shows up to three budgets in the saved order and expands to show every budget. Tapping a budget opens it with Edit, Delete and the payments it counts. Holding and dragging reorders them, with the others making room, and saves their order across devices. Each tile shows a progress ring and the category symbol. Category management lives under More.
- Monthly recurring expenses and income are generated as confirmed transactions when Trekk opens and an item is due.
- Spending analytics include a current filtered category breakdown and week/month/year trend.

**Accept when:** a configured budget reports the current month's remaining amount and live progress, a savings goal preserves its target and saved amount, a due recurring item is recorded once, and custom category appearance persists across launches.

### FR2: Auto-logging (Phase 2)
- A "Log Bank Alert" App Intent accepts the app name and notification body. A "Log Expense" App Intent accepts amount, merchant and card name for Wallet (Apple Pay) payments.
- Both intents post a local push notification confirming what was logged.
- When Trekk opens, a bar above the tabs says how many payments were logged since the user last looked, with Review. It leaves by itself.
- It should work without opening the app. Verify locked-phone behaviour on a real device.
- The app bundles signed `.shortcut` automation files (notification trigger and Wallet trigger) and provides setup guides in the More tab.
- Each provider has an isolated parser with its own tests.
- Parser formats come only from real, anonymised samples. **Never guess a format.** An alert no parser knows is recorded only when it plainly says that the payment went through and has one amount and one name.
- After each update, alerts that could not be read before are read again.
- An alert that arrives late is filed at the time written in it.

**Accept when:** supported samples parse correctly, unrecognised payment messages create a review item with no invented values, and a confirmation notification appears after each auto-logged transaction.

### FR3: Duplicates and transfers (Phase 3)
- The same provider reference on the same account and transaction type marks a repeat.
- Without a reference, a possible duplicate goes to review. It is never deleted automatically.
- Two sides of a transfer or reload become one transfer. Unclear matches go to review.
- Refunds can be linked to the original expense.

A QR payment counts as one half of a transfer only when it goes to the user's own name.

A declined card payment never counts. Fuel paid through Setel counts at the final price, not the amount on hold.

**Accept when:** RM50 moved from Maybank to TNG followed by an RM12 payment shows RM12 spending, and two real RM12 purchases both remain.

### FR4: Review inbox (Phases 2 and 3)
- Show the reason for each item. The user can edit, confirm or discard it.
- Promotions, notices and questions to approve a payment stay out of Review. The ones that mention an amount can be seen for 30 days and brought back.
- Trekk learns on the phone from what the user dismisses or brings back.
- An alert that says money moved always goes to Review when it can't be read.
- An alert waiting in Review is recorded by itself once an update can read it, unless the same payment seems to be recorded already.

### FR5: Scanning (Phase 4)
- Scan with VisionKit or import an image, then extract text with Vision.
- Bill Splits uses local text recognition and English and Malay rules to suggest merchant, date, prices, quantities, adjustments and total. Review the source, fix uncertain numbers and reconcile the bill before saving. The standard Scan Receipt form remains available for a single transaction.
- The user must confirm before a scan counts in totals.
- No model download or internet connection is required. Assignment suggestions use local rules, with optional Gemini Nano on supported Android phones. The user confirms assignments.

**Accept when:** per-field accuracy is recorded on 30 to 50 real samples, including BM and faded receipts.

### FR6: Summary (Phase 4)
- Monthly spending, income and a spending-by-category chart.

### FR7: Export and lock (Phase 5)
- CSV export and an optional app lock using Face ID with passcode fallback.

### FR8: Auto-categorization (Phase 2)
- Assign a category to each new transaction from its merchant, using the categories the user has already confirmed for that merchant.
- Automatic logs save a short shop name: the usual name for known chains, or the name without its company suffix. Typed names are kept as typed.
- Names of people and names nothing recognises go to Other. Don't guess.
- With no history, fall back to keyword rules (generic words plus a library of Malaysian and global chains), then to Other. Money in goes to Income, never to a shop's category.
- After an automatic log is saved, an on-device model may pick one of the user's categories for a merchant the rules can't place. It runs in the background after the save and again when the app opens, never changes a row the user has edited, and its pick is marked "auto". It gets each category with its subcategories and must name the word in the shop's name it went by; code checks that the word is there.
- Mark automatic categories as "auto" so the user can see and change them.
- Learn from each confirmed or changed category. Store the learning on-device.
- Flag possible duplicates and errors in the review inbox (FR3 and FR4).

**Accept when:** after the user confirms a merchant's category once, the next transaction from that merchant gets the same category with no input.

### FR9: Loans & BNPL
- Debt shows the total owed, the next 30 days and what is overdue, then the next payments, a card for each active debt, and monthly repayments. Overdue payments are never hidden.
- Repayments holds what looks ahead: commitments by month, 7, 30 and 90 days, the debt-free month, the optional repayment budget, the debt service ratio (this month's instalments ÷ monthly income, unavailable without an income) and the cash forecast. The full schedule is folded by month, or by provider when more than one plan has something left to pay. Provider shows a subtotal per plan for upcoming instalments. Paid instalments show a subtotal per plan in Month and Provider. The plan schedule shows each individual instalment.
- One add sheet for an instalment plan or a running balance. Providers are chips; their account is created on first use.
- A plan's repayment comes from the lender's exact instalments, the lender's total, the lender's monthly and first payment, or a clearly labelled estimate (0%, % per month, % per year, reducing balance) from a versioned provider rule with its source and date. Lender figures always beat estimates.
- The sheet asks only for what the chosen provider has: its own tenures, 0% or a rate per month, and no down payment for PayLater providers. Another lender has every field. Charges reopen exactly as they were saved.
- A new plan can be filled in from screenshots of TikTok PayLater's English pages, read on the phone. Figures are used only when they add up, what should be checked is named, and the user still taps Add. Images and their text aren't kept. A long product title is shortened to words from that title, written with even capitals.
- A saved TikTok plan can be corrected from the same screenshots in Edit plan. Only amounts and dates change, the changes are named before Save, and paid instalments keep the amount that was paid.
- Trekk suggests a category, with its subcategory except for food, from what the user chose before and from the words of the shop, note or item. For a plan it can also read the item's picture, on the phone. Everyday words, above all food, are in the app, so this works without internet; the on-device model reads what they don't know. Other is never learned from.
- A picture added for an item is cut out and put on white on the phone, and the user can keep the original instead.
- Identical orders are one plan with a quantity. The form is for one order; each instalment is multiplied, never split again.
- Ticking an instalment offers a logged payment to that lender that is larger, as the one it is part of.
- A payment for a plan is listed under what was bought, with the plan's picture. An item in a bill opens its plan.
- A plan has a category and an optional subcategory, which its payments carry.
- Goals shows what is owed and the plans due next, and adds a plan.
- Each unpaid bill is reminded on the provider's chosen day before it, the day before and on the due date, on both phones.
- Bills & Debt is one page, opened from Home or More, with a Bills and a Debt half. Bills shows what is left to pay in a month, overdue bills first (also those from earlier months), and folds away what is paid.
- Track in Bills: ticking records the instalment payment; automatic plans pay on the due day; reminder only marks it paid without a transaction. Running balances are ticked by hand.
- Provider page (its next bill, plans, Record payment) and plan page (what remains, progress, next and last payment, total, schedule, payments, cost, how the provider works, Settle in full, edit, cancel, delete).
- Settle in full records the lender's quote; a difference becomes a rebate or fee correction, saved together with the payment.
- The add/edit sheet, like other forms, keeps a draft when the user leaves the app. Saving, cancelling or completing dismissal clears the draft, and one older than an hour isn't brought back. A split explicitly closed with Keep draft can be resumed.

**Accept when:** adding a plan adds nothing to spending; ticking one instalment adds exactly that instalment as an expense and lowers the bank balance and the debt once; instalments already paid create no transactions; editing a plan never changes recorded payments.

### FR10: Cash forecast
- A 90-day day-by-day cash forecast from bank, cash and e-wallet balances, recurring income and expenses, subscriptions, unpaid instalments, essential spending and a minimum buffer. It finds a shortfall before payday even when the month ends positive.
- An optional explanation by the on-device model only rewords the figures of Monthly Report.

**Accept when:** every figure on these screens is computed by plain code and the result is the same with AI off.

### FR11: Backup and sync

- Needs an account, as all of Trekk does. Nothing leaves the phone before login.
- Saving never waits for the network; changes made offline go up later, and the newest edit wins.
- A new phone gets everything back after login. First login with data on both sides merges without losing transactions.
- One payment logged by two phones counts once. Unclear cases go to Review.
- Logging out keeps the phone's data. A different person's login never uploads or silently replaces it.
- The user can delete their account and all cloud data in the app.

- Money moved between the user's own banks is one transfer, even when each phone sees only one of the two alerts and Trekk can't read one bank's wording. Without the other bank's matching alert, an unread alert stays in Review.

**Accept when:** two phones on one login show the same accounts, transactions and balances, and no login can read another's rows.

### FR12: Profile

- More → Profile is the one page about the user: picture, username, email, ways to sign in, Sign Out and Delete Account. When the login has expired, Sign In is there.
- A username belongs to one login only, whatever the capitals: 3 to 20 letters A to Z, numbers, dots or underscores. Trekk asks for one once after a Google login. Logged in, it can be changed but not removed.
- The first page signs in: an email or username and a password, or Google below. A mistake is said right under the field it is about.
- Sign up is three pages with a progress bar: an email, a password typed twice, and a username. Home opens only after that. Both the email and the username sign in. A 6-digit code sent to the email comes after the first page (switched on 26 December 2026) and is checked as soon as it is complete. An email that already has an account stops there: no code is sent, and the page says under the field that there is an account, or that it signs in with Google. Signing up never opens an existing account.
- Profile changes the username, email and password and shows the ways to sign in, after unlocking the phone again. New passwords have at least 8 characters and no other rules, except that very easy ones are refused.
- Forgot password sends an email. Its link (or code) leads to choosing a new password, and then back to Sign in; nobody is signed in by it. An account that only uses Google gets its first password this way and keeps Google. Trying to sign in to it with a password says that it has none yet. When no account has the address, or it was never confirmed, the page says so under the field and sends nothing. An account whose email isn't confirmed can't be reset.
- After signing in, the logo waits in the middle of the screen until the data is here, then comes closer and gives way to Home. When the data can't be fetched, the page offers Try Again and going on without it.
- A Google account can be connected to one Trekk account only, and not when its address already belongs to another.
- Password fields: one backspace deletes one character, the cursor can be placed anywhere, and an eye shows the text.

- Each account has its own data and settings on the phone. Signing in, signing out and switching never erase or mix them. Sign Out asks once and uploads what is waiting; what can't go up stays for the same person's next sign-in. Data recorded without an account (possible until build 97) is offered once after signing in, to copy or to keep separate.
- An email that isn't verified has Verify beside it in Profile: a 6-digit code sent to it verifies it. The sixth digit checks the code at once.

**Accept when:** signing out and in again loses no record, also without a connection, nobody on a phone sees or uploads another person's data, Home is reached only with an account, no two logins have the same username, and a password is never stored or logged by the app.

### FR13: Planning
- Budgets can be daily, weekly, fortnightly, monthly or yearly, with alerts at 80, 95 and 100%. Compact cards show spending and a short status. Budget details and editing show the configured limit.
- Savings goals can have a deadline, which shows the amount needed each month, and automatic saving.
- Recurring items can repeat daily to yearly and can be transfers. Bills can have a changing amount and an end date.
- While the iPhone app is signed with a free Apple account, the user's Mac renews it by itself over Wi-Fi. If that fails, both phones say so 3 days and 1 day before it stops opening.
- Money borrowed with a due date is reminded 3 days before, the day before and on the day.
- A notification on the phone says when a new version has been installed.

### FR14: People
- Paybacks, on Home and in More → People, has one card for each person with what they owe the user or the user owes them. Paying for someone, someone paying for the user, loans, shared bills and repayments make one balance, and repayments cover the oldest first. A repayment or purchase that is already in Transactions can be linked instead of recorded again; taken out, it counts as before. People are remembered by name and can be renamed or joined. A bank payment is linked to a person by itself only when its name was linked to them before and the amount is exactly what is open, with Undo; otherwise Trekk asks. Who owes the user can be asked for payment with a message and the QR of a chosen account. Money between people counts as neither spending nor income, only the user's own share does. Earlier splits keep their refund accounting. Bill Splits open from Paybacks. New Bill Splits offer Equally, Amount, By item and Percentage in one form, preserve receipts across method changes and show personal share separately from settlements. The four methods support allocation with integer sen and largest remainders. Participants, contributions and recorded repayments are separate. A purchase counts only the personal share immediately, cash moves only for contributions and repayments, and outstanding personal claims affect net worth. See BILL_SPLITS.md for sync and verification.

**Accept when:** none of it counts as spending or income, except that a friend's repayment of a shared bill lowers it to the user's own share.

### FR15: Faster entry
- Templates, subcategories, item lines, and duplicate.
- A new transaction can be filled in from a page of templates with their icons, details and a search.
- Saving with something missing or wrong scrolls to that field and says what it needs under it, in every form.
- Statement import from a PDF or screenshots, read on the phone. The user checks every row before saving, and the file isn't kept.

### FR16: Statistics and reports
- Account rows in Balance, Spending and Net Worth match the account card logo or icon. Detailed bar charts show a subtle grid even across dates with no activity.
- A Statistics tab with balance, spending, income and cash flow for any period and filter, compared with the period before, with CSV and PDF. Numbers roll to their new value when the period, a filter or a search changes them.
- Charts use the categories' colours. A ring on Spending, Income, Transactions and Monthly Report shows a category's amount and share when it is touched; on Spending and Income the bars then show that category.
- Transactions is a page of its own, opened from Home and More. On iPhone its title collapses as the list scrolls, and the date beside the menu follows the top day group. Transactions and Statistics use the same bottom panel for the period and filters. Custom dates use the same semibold text as the calendar period.
- A monthly report with a health score, net worth, a calendar and saved filters.

**Accept when:** every figure matches Transactions for the same dates.

### FR17: Appearance and accent colour
- More → Preferences offers Appearance and Accent colour separately. Each device remembers its own choices. The default remains Dark and Trekk Orange.
- Offer seven presets, a custom hue slider, a preview of either appearance and Reset to default. Preserve navigation and form contents when changing colours.
- An accent changes controls and single-series highlights. Selected chips and segments use a filled background in both appearances. Financial statuses, paired cash flow, category identity, account artwork and neutral surfaces stay independent.

**Accept when:** the chosen accent follows both appearances after relaunch, reset restores the original Dark accent, and the preview leaves the saved appearance untouched.

## 9. Privacy and security

- Financial data may go only to Trekk's own Supabase project, and only after the user logs in. This includes the text of alerts kept in Review. It is not end-to-end encrypted: whoever manages the project can read it. No analytics. No Private Cloud Compute or third-party AI in version 1. The optional AI explainer uses the on-device model only and receives only figures Trekk already calculated. Background categorising sends the on-device model only a merchant name and the user's category names.
- PayLater providers and banks are shown with their own app icons, at the user's request; another lender has a bank icon. They are trademarks, so review this before publishing.
- Check for OTP, TAC and verification codes **before** parsing, AI, logging or saving. Discard matches.
- Only recognised payment, transfer, reload or refund messages are parsed. A message that looks financial but is not plainly a completed payment creates a review item with the provider, received time and filtered raw text. A message without an amount isn't stored. Promotions with an amount are kept as discarded rows, so Trekk can learn from them.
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
- Final app name.
- TikTok PayLater's buyer fee is read as 1.5% per month of tenure plus 8% SST on the fee; the source table was unreadable. Check against a real checkout.
- Atome, Grab PayLater, Lazada PayLater and Boost PayFlex have defaults from published pages and articles. None has been checked against a real checkout.

Bills and subscriptions without a picture display their selected category or subcategory icon.
