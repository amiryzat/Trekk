# Version history

The app version lives in `Trekk.xcodeproj/project.xcproj`:
`MARKETING_VERSION` (the user-facing version) and `CURRENT_PROJECT_VERSION` (the build number).

**Rule:** when a change is merged to `main`, add an entry below. Bump `CURRENT_PROJECT_VERSION` for every build installed on a device. Bump `MARKETING_VERSION` only when the user asks for a new version.

## Current

- **Version:** 1.0 (build 59)
- **Phase:** Basic MVP complete; Phase 3 in progress
- **Head:** see `git log -1`

## History

### Docs (build number not bumped), Fable skill rule

- Renamed `SKILL.md` to `FABLE_SKILL.md`. `CLAUDE.md` (and `AGENTS.md`, which links to it) tells every agent to follow it for each prompt and not to edit it.

### 1.0 (build 59), Flat Light-mode cards

- Light-mode cards use their existing solid surfaces and hairline borders without outer shadows. Dark-mode cards keep their existing appearance.
- Compiled and installed on Amvx. The source audit found no card-specific shadow overrides. Visual verification in both appearances remains pending. No automated tests ran.

### 1.0 (builds 55–58), Home spacing and Bills refinements

- Build 55 tightens the gap between the My Cards pager and the income and expense cards.
- Build 56 matches Recent Activity row sizing and spacing to Transactions and keeps the date in each preview row.
- Build 57 confines the ambient glow to the main tabs. Bills and secondary screens use solid theme backgrounds.
- Build 58 formats unpaid due and overdue dates with English ordinals, such as `Due 5th` and `Overdue since 21st`. Paid status and the account prompt are preserved.
- Build 58 compiled and was installed on Amvx. A standalone Swift check verified all 31 ordinal days. Visual checks in Dark and Light remain pending. No app test suites ran.

### 1.0 (build 54), Softer Light-mode accents

- Light mode uses warm coral orange for controls and charts, peach icon badges, and lighter neutral card shadows and borders. Links and button labels use contrast-appropriate colors. Dark keeps its existing palette.
- The Light-mode Spending Trend uses a thinner stroke, a lighter area fill, and no line glow. Dark keeps its existing chart styling.
- Compiled and installed on Amvx. The user confirmed the update by asking to push. No automated tests ran.

### 1.0 (build 53), Light appearance and subscription actions

- More → Appearance switches between Dark and Light and remembers the choice across launches. Dark remains the default. Light uses an off-white canvas, white cards, and higher-contrast labels, badges, and form placeholders. Account cards stay charcoal in both modes.
- Subscription forms place their actions below Category. Save changes and the centered Delete Subscription button scroll with the form. Delete still opens a confirmation.
- Build 53 compiled and was installed on Amvx. The contrast and simulator UI tests passed on build 51, covering both appearances, relaunch persistence, and the main screens and forms. The build 52 test run was stopped at the user's request. Build 53 received a device compile and install check only.

### 1.0 (build 47), Subscription edit form

- Bills and Goals open existing subscriptions in Edit Subscription with the saved amount filled in. The Add Subscription form starts with an empty amount.
- Built, installed and launched on Amvx. The form behavior awaits phone verification. No automated tests ran.

### 1.0 (build 46), Monthly Bills checklist

- Home opens a Bills sheet with month navigation, paid and remaining totals, money in, and coverage by account.
- Subscription rows open their settings. Bills supports automatic expenses, expenses recorded on check, and reminder-only checks.
- Unticking or deleting a linked expense reopens its cycle and preserves later paid cycles. Automatic expenses catch up when Trekk becomes active.
- Built and installed on Amvx. The simulator stopped before the tests ran, and further testing was deferred for phone review.

### 1.0 (build 44), Weekly trend, subscription payments and category transfer

- Home Spending Trend opens in the current Monday–Sunday week. Month and year remain selectable.
- Subscriptions uses the Goals section header and shared Add pill. Payment checkboxes now live inside subscription rows, with Undo for new logged expenses. Deleting the latest linked expense restores the exact due date.
- Categories uses a From/To transfer sheet and an explicit swipe action to avoid the list update crash observed on build 40. Transfers can move a lone category budget. Two existing budgets require a different destination or a decision in Goals.
- Built and installed on Amvx. No automated tests ran. The new rollback and category transfer flows still need phone verification.

### 1.0 (build 38), Subscriptions and Home Bills

- Goals and More → Recurring show subscription service names, logos, next dates and billing amounts, with a monthly equivalent total in MYR. The form supports weekly, monthly, three-month, six-month and yearly cycles.
- Home Bills advances the next billing date when ticked. When I tick it also records a confirmed expense on the chosen account with its category and payment method. Reminder only advances the date.
- Built and installed on Amvx. First launch with existing data and bill ticking await phone verification. No automated tests ran.

### 1.0 (build 36), Recent Activity transition and UI refinements

- Recent Activity's View link selects Transactions and slides it in from the right over Home. Home shifts left slightly and dims underneath. Direct tab taps and Reduce Motion use the usual tab switch.
- The Transactions donut defaults to the current Kuala Lumpur calendar month and labels the active period. A custom range applies to the donut and list. Clear restores the monthly donut and full transaction history.
- My Cards tracks horizontal drags, settles with a velocity-aware spring, and resists pulls past either end. The More menu cards hide their trailing chevrons.
- Built and installed on Amvx. The user confirmed the Recent Activity transition. The chart default, card swipe and More menu changes have no recorded phone confirmation. No automated tests ran.

### 1.0 (build 29), Spending Trend alignment

- Give the Monday and Sunday gridlines equal horizontal insets. Position labels with the same plot coordinates as gridlines and data points in all three ranges.
- Scrubbing selects the day or month under the finger when that bucket has a plotted point.
- Built and installed on Amvx. No tests ran. Visual alignment and scrubbing await phone verification.

### 1.0 (build 27), merchant auto-categorisation

- Suggest categories from the latest confirmed transaction for the same merchant, then from keyword rules and Other when available. Learning uses the on-device transaction history.
- Show suggested categories in transaction forms and mark categories assigned by Apple Pay and bank alerts as Auto until confirmed or changed.
- The iPhone build compiled and was installed on Amvx. No tests ran. First launch with an existing store and merchant learning await phone verification.

### 1.0 (build 26), flat cards, account deck and category cleanup

- Replaced custom liquid-glass surfaces with solid charcoal cards. My Cards now uses a right-peeking deck with swipe, edge-tap and pager navigation.
- Categories with automatic icons now use contextual symbols across category management and transaction rows.
- Consolidate recognized category aliases and spelling variants on launch, preserving transaction and recurring references and moving a lone category budget. Categories with separate budgets are left for review.
- Build 26 compiled and was installed on Amvx. The final deck transition and category migration await phone verification.
- Updated the project handoff with remaining gaps in automatic logging, transfer pairing and refund linking.

### 1.0 (build 20), no double log for Apple Pay + bank notification

- One Apple Pay purchase on a bank card fired the Wallet automation and the bank's "card payment" notification; each logged its own expense. `CardPaymentDuplicate` now drops the second one when account and amount match, the two come from different channels (Wallet vs a bank card-payment notification) and they are within 5 minutes. Merchant spelling is ignored. Works whichever arrives first.
- Same-channel repeats, bank transfers and purchases outside the window still log normally.
- New tests compiled, not run. Device build and install only.

### 1.0 (build 19), Date Range starts on the 1st

- The Date Range filter's default From date (and the date Clear resets to) is the 1st of the current month in Kuala Lumpur time, instead of one month before today; To stays today. New `Ledger.startOfMonth(containing:)` with one test (compiled, not run).
- Device build and install only; nothing tested.

### 1.0 (build 18), fewer categories in the spending card

- Spending by Category shows the top 4 categories by actual spend plus "Other" (all five show when there are only five). Ranking follows what was spent in the selected period, so it adapts to habits and date filters; no stored settings.
- Updated the grouping test and added one ranking test (compiled with `build-for-testing`, not run).
- Device build and install only; nothing tested.

### 1.0 (build 17), back to the smooth Transactions animations

- Removed the In / Out / Net footer and the expandable "X more" category list from Spending by Category; `Ledger.cashflow` is gone and `Ledger.categorySpending` groups to the top 5 plus Other again (Ledger and its tests restored from before build 12).
- Date Range card and Spending by Category card use the original `.snappy` transition and the original donut (`.transaction { animation = nil }`) instead of the clipped height-reveal frames from builds 12 to 16, which made the screen feel heavy.
- Kept: compact rows, `note - merchant` titles and the scroll-synced header date.
- Nothing tested; device build only.

### 1.0 (build 16), donut follows the card

- Removed the donut's chart-specific animation override and `.compositingGroup()` from build 15. A simulator recording showed the ring separating from its centre label during the card's open/close animation; it now inherits the card's transaction.
- Added `DateFilterAnimationUITests` (calendar open, Clear, repeated double-taps; the Spending summary returns to its original position). It passed on the dedicated "Trekk UITest" simulator.
- Device build and installation succeeded. Smoothness on the phone remains unverified.

### 1.0 (build 15), synchronized Date Range layout animation

- Date Range controls stay mounted and reveal from the top through a clipped height animation, replacing fade/move transitions.
- Calendar toggling and Clear use matching non-bouncy ease-out timing and respect Reduce Motion.
- Donut animation suppression applies to chart contents; its fixed outer box follows the parent card's layout movement.
- Device build and installation succeeded; 16 Ledger and two scroll-date tests passed. On-device animation synchronization remains visually unverified.

### 1.0 (build 14), compact rows and scroll-synced dates

- Removed pinned black date bars and added a compact active date beside the Transactions header menu.
- Reduced Transactions row typography and padding; shared transaction titles prepend nonempty notes while preserving entered casing.
- Replaced per-frame date geometry dictionaries with boundary-only updates and reused filtered selections within each screen update.
- Device build and installation succeeded; all three focused title and scroll-boundary tests passed. Phone scrolling performance and visual alignment remain unverified.

### 1.0 (build 12), Smart Automation and category breakdown

- Combined automation setup into Smart Automation with Apple Pay and Bank Login tabs; existing Shortcut flows are unchanged.
- Added a top-four category legend, expandable remaining categories with exact amounts, and filtered In/Out/Net cashflow totals.
- Replaced the category card's spring transition with a top-aligned clipped ease-out reveal and isolated the fixed-size donut from expansion animations.
- Device build and installation succeeded. Automated tests and visual checks were not run.

### 1.0 (build 9), Wallet CSV import and export

- Added semicolon-delimited Wallet CSV import with preview, signed MYR amounts, Kuala Lumpur timestamps, and duplicate safeguards.
- Missing accounts and categories are created automatically; notes, labels and Wallet payment details are preserved.
- Added transaction CSV export and payment-method editing without losing imported labels.
- Device build and installation succeeded; user confirmed the feature works on their phone. Automated tests were not run.

### 1.0 (build 7), review alerts in More

- Home no longer lists "Needs Review"; the items stay in More → Review Inbox (the Home bell opens it too).
- Deleting a row that holds raw notification text now hides it and keeps the text.

### 1.0 (build 6), receipt OCR

- Added single-receipt document camera and receipt-image import under More.
- On-device Vision OCR suggests merchant, labelled total and receipt date for user confirmation.
- No image or extracted text persistence; nothing counts before the user saves the form.

### UI polish on top of build 5 (not bumped)

- Spending Trend: scrub readout with curve-aware placement; marks, gridlines and labels share one x position
- Spending Trend plots through future-dated expenses
- Transactions can be dated any day (no one-day-ahead limit)
- Transaction rows use the category's real icon; OpenAI/ChatGPT and similar merchants are auto-categorised as Subscriptions
- Goal cards: `+ Add` button adds to the saved amount
- RM prefix and clear (×) button on all money and text form fields
- Transactions: search bar with the date filter beside it, shorter hint
- Dimmer orange canvas glow

### 1.0 (build 5), Goals hub

- Replaced the Categories tab with a Goals tab combining budgets and savings goals.
- Moved category management into More.
- Added animated live progress bars to budget and savings-goal cards.

### 1.0 (build 4), basic MVP completion

- Added overall and category monthly budgets with dashboard remaining budget.
- Added monthly recurring expense and income generation when Trekk opens.
- Added custom category icons and colours, credit-card accounts and transaction date sorting.

### 1.0 (build 3), notification presentation

- Auto-logged bank and Apple Pay confirmations use `Logged RM 8.00` as the title and `Merchant · Account` as the body.

### 1.0 (build 2), Phase 3 in progress

- Parse the supplied TNG received-transfer notification format.
- Pair unique opposite notification legs across owned accounts into one internal transfer.
- Send ambiguous transfer matches to the Review Inbox.
- Parse outgoing transfers from GXBank ("Your transaction RM… is successful") and Touch 'n Go ("You have successfully transferred…") so GX/TNG → Ryt pairs too.
- Setup guide names Touch 'n Go eWallet as a notification source; `SHORTCUTS_SETUP.md` rewritten to match the app.
- Removed the old Codex branches and worktrees (balance-adjustment work was already merged; the Montserrat/old-UI branch was dropped).

### UI refresh (build number not bumped)

- `1def58d` Bank cards: dark glass with inner bloom, nothing drawn outside the card edge
- `11c9888` Card pager pill is tappable and scrubbable, synced with the carousel
- `75f822e` Scroll-linked pill pager replaces the system page dots
- `27f0316` Forms (transaction, account, category) keep the original solid style
- `1acb6e7` Transactions tab: one glass card per day with inset dividers
- `e838c35` Home Recent Activity as one glass card with a `View >` link
- `c8c2229` Section headers align with the cards
- `53c4204` Softer card borders, glass kept on grouped rows
- `b6e7b68` Trend chart animation stays inside the card
- `73fd9f3` Black canvas with a top-right glow; liquid-glass cards
- `e8c7d92` Spending trend W / M / Y range switch
- `c4056e1` System font, icon-only tab bar, Subscriptions default category


### 1.0 (build 1), Phase 1 in progress

- `5af49d5` Point the Add transaction UI test at the tab bar
- `32839c2` Add transaction moves into the tab bar (centre +); More tab added (placeholder)
- `b37008b` Hide the amount hint while a decimal point is being typed
- `18469d8` Amount input stops at two decimal places
- `f3ff9a3` Phase 1 manual tracker app; bundle ID `com.amiryzat.trekk`
- `4372654` Money Tracker PRD v0.1 and working-method skill
