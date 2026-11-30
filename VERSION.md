# Version history

The app version lives in `Trekk.xcodeproj/project.xcproj`:
`MARKETING_VERSION` (the user-facing version) and `CURRENT_PROJECT_VERSION` (the build number).

**Rule:** when a change is merged to `main`, add an entry below. Bump `CURRENT_PROJECT_VERSION` for every build installed on a device. Bump `MARKETING_VERSION` only when the user asks for a new version.

## Current

- **Version:** 1.0 (build 15)
- **Phase:** Basic MVP complete; Phase 3 in progress
- **Head:** see `git log -1`

## History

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
