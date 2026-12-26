# Trekk (MoneyTracker)

On-device iOS expense tracker (MYR). Source of truth: `PRD.md`. Keep every Markdown file (including `PRD.md`) in step with what ships, without asking. Ask before changing signing settings.

## Current phase

**The basic MVP is complete.** Automatic transaction logging, notification-based internal transfer pairing, and Bills & Debt / Loans & BNPL (PayLater plans, running balances, cash forecast, affordability check) are implemented. Phase 3 still has gaps in transfer matching, general duplicate detection and refund linking. A UI refresh (glass design, trend ranges) was done after Phase 2; see "UI decisions".

### What is done

| Phase | Feature | Status |
|-------|---------|--------|
| UI | The period panel moves without trembling on the iPhone; a held row's menu belongs to that row | Build 127, iPhone only. Movement measured on the simulator, not yet confirmed by the user. |
| UI | Budgets as tiles with a ring around the category's icon | Build 126, Android 0.12.6. Looked at on simulators, not yet confirmed by the user. |
| UI | Charts in the categories' colours, and a ring to touch on Spending, Income, Transactions, Trips and Monthly Report | Build 125, Android 0.12.5. Looked at on simulators, not yet confirmed by the user. |
| UI | Numbers that follow a filter, search or period roll to their new value, digit by digit | Build 124, Android 0.12.4. Looked at on simulators, not yet confirmed by the user, who asked for no tests. |
| UI | Balance, Spending and Net Worth reuse the account card logo or icon. Statistics bar charts have horizontal and dashed date guides. | Build 123, Android 0.12.3. Phone check pending. |
| 1 | Manual CRUD for accounts, categories, transactions | Done |
| 1 | Transaction list grouped by day, monthly spending total | Done |
| 1 | Spending-by-category donut chart (Swift Charts) | Done |
| 1 | Search and date-range filter on transactions | Done |
| 1 | Validation (amount, names, transfers, dates) | Done |
| 1 | Default categories seeded on first launch (incl. Subscriptions) | Done |
| MVP | Overall and category monthly budgets; remaining budget on dashboard | Done |
| MVP | Monthly recurring expenses and income generated when the app opens | Done |
| People | Bill Splits in More → People. Build 121 and Android 0.12.1 remove the Home and Bills & Debt shortcuts. Keep contextual actions for transactions and balances in Who Owes Who. Receipt pages, four methods, separate settlements and sharing. | Build 120, Android 0.12.0. Synthetic OCR, ledger and UI checks in BILL_SPLITS.md. Real receipts pending. |
| UI | Subscriptions in Goals and More → Recurring, with a monthly checklist in Bills & Debt | Done. The add and edit actions scroll below Category. Phone check of the scrolling actions pending. |
| 4 | Monthly Report, Money Plan, Net Worth (More); Reports became the Statistics tab in build 112 | Build 76, Android 0.9. Checked on simulators, not yet by the user on a phone. |
| 5 | App Lock (Face ID or passcode; PIN on Android) | Same |
| Plans | Budgets of any length, goal deadlines and automatic saving, bills with a changing amount or end date, any repeat cycle, repeating transfers, Reminders | Same |
| Plans | Templates, typing a payment as a sentence, subcategories, item lines, Item Prices, Statement Import, calendar, saved filters, Duplicate | Same |
| Plans | Who Owes Who, Bill Split, Trips | Same |
| UI | More → Appearance switches between Dark and Light and persists the choice | Build 54 refines Light accents and elevation. Installed on Amvx and confirmed by the user. |
| MVP | Custom category icons and colours | Done |
| MVP | Bank, cash, e-wallet and credit-card account types | Done |
| MVP | Transaction history sorting (newest/oldest) | Done |
| MVP | Goals tab with animated budget and savings-goal progress cards | Done |
| 2 | `LogTransactionIntent` — bank notification → confirmed transaction | Done |
| 2 | `LogApplePayIntent` — Wallet trigger → confirmed expense | Done |
| 2 | Merchant auto-categorisation | Done (build 27). Uses the most recent confirmed category for the exact merchant, then `CategoryRules` keywords (about 950 generic words and Malaysian and global chains; longest match wins), then Other when that category exists. After saving, `AICategorizer` fills uncategorised or auto-Other bank-alert and Apple Pay expenses with the on-device model. Shipped in build 66 (user confirmed by asking to push). |
| 2 | Short shop names on automatic logs | Done. Shipped in build 67 (user confirmed by asking to push). `CategoryRules.shortName`: known chains get their usual name without the branch ("7-ELEVEN MALAYSIA SDN BHD" → "7E"); other names lose "(M) SDN BHD", "BERHAD" and anything after. |
| 2 | Ryt Bank parser (sent, paid, card, received patterns) | Done |
| 2 | GXBank parser (received pattern) | Done |
| 2 | OTP/TAC filter (discards before any parsing) | Done |
| 2 | Apple Wallet bare-amount duplicate filter | Done |
| 2 | PaymentMethod detection (card, QR, bankTransfer) | Done |
| 2 | Local push notification on successful auto-log | Done |
| 2 | Belanje-style confirmation notifications (`Logged RM 8.00`; `Merchant · Account`); transfers say `Saved as a transfer ✓ RM 1.00`, `From → To` (build 72, Android 0.5) | Done |
| 2 | Bundled signed `.shortcut` files (notification + Wallet triggers) | Done |
| 2 | Setup guides in More tab (notification + Apple Pay) | Done |
| 2 | Account `startingBalanceSen` with computed balance display | Done |
| 2 | Review inbox UI (view raw text, convert to transaction, dismiss) | Done |
| 2 | Raw notification text stored on review items | Done |
| 2 | JSONL export of review log for parser development | Done |
| 3 | Internal transfer pairing (matching amount across owned accounts within 10 minutes) | Done |
| 3 | Ambiguous transfer matches routed to Review Inbox | Done |
| 2 | Promotions and notices stay out of Review; Trekk learns from what is dismissed or brought back (`AlertNoise`) | Build 89, Android 0.9.13. Sorted the 29 alerts that waited in Review correctly; not yet confirmed by the user. |
| UI | "Logged 2 new transactions · Review" above the tab bar after opening Trekk | Build 89, Android 0.9.13. Tested on simulators, not yet confirmed by the user. |
| 2 | TNG received-transfer parser | Done |
| 2 | Outgoing transfer parsers: GXBank "Your transaction RM… is successful", TNG "You have successfully transferred…" (so GX/TNG → Ryt pairs) | Done, verified on the phone; unit tests not run |
| UI | Spending trend with W / M / Y range switch (Mon–Sun weeks, KL time) | Done |
| UI | Neutral dark and light surfaces without the orange glow, one set of colour tokens, contrast by WCAG 2.2 AA, Increase Contrast, and rows that fit very large text | Build 113, Android 0.11.1. Every colour pair is measured by a test; looked at on simulators, not yet confirmed by the user. |
| UI | Home "Recent Activity" as one card; Transactions as one card per day | Done |
| UI | "Subscriptions" default category (one-time add on existing installs) | Done |
| UI | Account cards with real bank logos, designs and icons; accounts screen as a wallet stack or a list; live card in the editor; hide balances; a Manage cards page on Home | Build 83, Android 0.9.9. The user likes the cards and their animation (25 December 2026). |
| UI | Small dots under the cards, nothing behind the last card, no entry buttons above them | Build 84, Android 0.9.10. Tested on simulators, not yet confirmed by the user. |
| UI | The spending trend's line follows the finger | Build 83, Android 0.9.9. The user likes the Android one and found the iPhone's jagged; build 86 makes it glide. Installed on the iPhone, not yet confirmed by the user. |
| UI | Dots under the card carousel; tap or scrub to go through the cards | Done. The iPhone moves through them since build 89. |
| 5 | Wallet-compatible CSV import (preview, duplicate skip) and export, More → CSV Import & Export | Done, verified on the phone (build 9). Build 71: a bank's plain name (`Provider.named`) goes to the only account at that bank, and payments dated before `balanceBaselineAt` get an earlier `createdAt`, so they don't move a balance the user set. Not tried on the phone. |
| 4 | Receipt scan (camera or photo import, Vision OCR) as form suggestions | Implemented; accuracy and phone check pending |
| UI | Smart Automation: one More card with Apple Pay / Bank Login tabs | Done |
| UI | Transactions header shows the date of the group at the top while scrolling; compact rows with `note - merchant` titles | Done |
| 3 | Apple Pay + bank card-payment notification logged once (`CardPaymentDuplicate`: account + amount + different channel within 5 min; merchant ignored) | Done (build 20), not yet verified on the phone |
| Debt | Bills & Debt (one Home card, also in More; the Bills checklist and Debt are two halves of one page since build 80 and Android 0.9.7): PayLater accounts, purchases (exact / confirmed total / estimate), monthly bills, payments as transfers, refunds, cancellations, fee corrections, possible late charges, reminders, 90-day cash forecast, affordability check, deterministic spending insights with optional on-device AI wording | Shipped in build 63 (user confirmed by asking to push). |
| Debt | Loans & BNPL (in Bills & Debt → Debt since build 81 and Android 0.9.8, before that in Goals): add sheet (Instalment plan / Running balance), provider chips with auto-created accounts, Compare rates, tenure tiles, charge modes incl. reducing balance, lender figures, instalments already paid, Track in Bills (Automatically / When I tick it / Reminder only), Settle in full, provider and plan screens, DSR and repayment budget | Shipped in build 63. Build 65: only paid instalments (and down payments) count as spending; form drafts survive leaving the app (build 64). Shipped after the user confirmed on the phone. |
| UI | A row's title is only the note and merchant the user kept; past merchants and notes are offered while typing; number fields take only numbers | Build 79, Android 0.9.4. Tested on simulators, not yet confirmed by the user. |
| UI | iPhone reminder on the day before Trekk's 7-day signing ends (`RenewReminder`) | Build 88. The Mac renews Trekk by itself, so it only comes when that failed. Tested on simulators; not yet seen on the phone. |
| UI | Logo on both apps, with every iPhone home-screen style (Default, Dark, Clear, Tinted) and an Android themed icon | Build 78, Android 0.9.3. Installed on both phones; styles not yet confirmed by the user. |
| UI | Movement and press feedback: cards caught while moving, `PressStyle`, springs on Android pages, vibration when a bill is paid | Build 77, Android 0.9.2. Installed on both phones; the feel isn't confirmed by the user yet. |
| 2 | Declined Apple Pay taps removed, Setel's final price replaces the hold | Build 75, Android 0.8. Needs Wallet and Setel in the iPhone's automation; not confirmed on the phone. |
| UI | Statistics tab instead of the Transactions tab; Transactions is a page of its own, opened from Home and More; period panel at the bottom of both | Build 112, Android 0.11.0. Tested on simulators, not yet confirmed by the user. |
| UI | Spending by Category card; top 4 categories + Other (builds 17–18). Build 90 repairs the movement the user filmed | Tested on the simulator, not yet confirmed by the user. |
| UI | The user's name instead of "Home" as the heading | Build 92, Android 0.9.16. Not tested, at the user's request; not yet confirmed. |
| UI | New sign-in page: logo made of moving dashes, Google's logo, little text, one button that follows the keyboard | Build 96, Android 0.9.20. Tested on simulators, not yet confirmed by the user. |
| Sync | Create Account flow, password reset, Account & Security, separate data for each account and the guest | Build 97, Android 0.10.0. Tested on simulators and against the live server with accounts deleted afterwards, not yet confirmed by the user. Email codes are on since 26 December 2026; a reset email wasn't tried for real. |
| Sync | Two buttons on the first page (Google, email or username) with Sign up below; sign up with email and password, then a username; an account is required; passwords from 8 characters | Build 98, Android 0.10.1. Tested on simulators and against the live server with accounts deleted afterwards, not yet confirmed by the user. Since the mail service is on (26 December 2026), sign up asks for a code from the email first. |
| UI | The logo leads from the login into Home, empty pages centred, no second Add button | Build 107, Android 0.10.9. Recorded and looked at on simulators, not yet confirmed by the user. |
| Sync | Connect Google opens Google's page after Face ID; someone else's Google account is refused | Build 107, Android 0.10.9. On the user's iPhone the page was still refused (26 December 2026); build 108 keeps asking, and the user's screenshot shows Google connected. |
| UI | Sign-in form on the first page, mistakes under their field, animated boxes for the code | Build 104, Android 0.10.6. Looked at on simulators, not yet confirmed by the user, who asked for no tests. |
| UI | Profile and Account & Security are one page, with Sign Out and Delete Account side by side | Build 110, Android 0.10.10. Tested on simulators and with a throwaway account on the live server, not yet confirmed by the user. |
| Sync | Verify beside an unverified email in Account & Security (6-digit code) | Build 102, Android 0.10.5. Tested on simulators and once against the live server with a code put there by hand. The mail service is on since 26 December 2026; the user hasn't confirmed it on a phone yet. |
| Sync | Unique usernames: sign up and log in with one, asked for once after Google | Build 93, Android 0.9.17. Tested on simulators against the live server, not yet confirmed by the user. |
| 2 | Eight more categories with subcategories, a page of icons to choose from, more words before the on-device model and a check on its answers | Build 119, Android 0.11.7. Tested on simulators, not yet confirmed by the user; the models' answers can only be judged on the phones. |
| UI | Transactions covers the tab bar on the iPhone too, going back always ends where it was opened, and its panel rises when it opens | Build 117, Android 0.11.5. UI tests passed and the movement was looked at on simulators, not yet confirmed by the user. |
| UI | The period panel slides down when the user goes to another tab and comes up again with its own | Build 116, Android 0.11.4. Recorded and looked at on simulators, not yet confirmed by the user, who asked for no tests. |
| UI | Statistics cards open into their page and the charts draw themselves; the same Income, Spending and other pages on both phones; moon and sun switch for Appearance | Build 115, Android 0.11.3. Recorded and looked at on simulators, not yet confirmed by the user. |
| UI | Filters as a short list with aligned choices, and no filter button beside the period | Build 114, Android 0.11.2. Looked at on simulators, not yet confirmed by the user, who asked for no tests. |
| UI | Transactions filters: types, accounts, categories, amount, dates with presets, four orders; chips for what is on; the ring and totals follow | Build 91, Android 0.9.15. Tested on simulators, not yet confirmed by the user. |
| UI | More page in grouped cards, and a soft blur under the status bar | Build 90, Android 0.9.14. Tested on simulators, not yet confirmed by the user. |

### Android (`Android/`)

Version 0.12.6 has the iPhone app's screens and features, sized for the user's Xiaomi 15T. The phone is logged in to the same account as Amvx and held the same number of records in every table on 23 December 2026. Real MAE and Touch 'n Go alerts are read and paired there (23 December 2026).

- **Detection.** `BankListener` (a `NotificationListenerService`) replaces Shortcuts. The user links each bank app to an account in More → Smart Automation; alerts from any other app are never logged. When an unlinked app with a bank's name sends a payment alert and the user has an account there, Trekk says so once, with Link and Don't ask again (`Notices.askToLink`). Linking also logs the missed alerts still on screen. Don't hard-code package names.
- **Flow.** OTP filter → repeat check → parser → transfer pairing → save, in one database transaction (`Store.handle`). `AlertPipeline.decide` makes the decision in plain Kotlin. Alerts it can't read go through `AlertNoise` (see "Promotions and notices").
- **Repeats.** The `seen` table keeps a hash of each alert, never its text. The same text from the same app within 10 seconds (by the alert's own time) is one payment. Alerts posted before the app was linked are ignored.
- **Different from iPhone on purpose.** No Wallet trigger, so no bare-amount filter or `CardPaymentDuplicate`; linking Google Wallet only produces review items, as there is no sample of its format. Android 15+ may hide alerts it takes for verification codes. Swipe-to-delete asks first, form errors are dialogs, and leaving a changed loan form asks before discarding. Deleting an account or category also moves the loan plans that use it.
- **Local AI** (`LocalAi.kt`, `domain/AiReading.kt`). Gemini Nano through ML Kit GenAI, only while Trekk is open, only on phones that have it; the Xiaomi has `nano-v2`, downloaded. Order for a category: history, `CategoryRules`, then the model. A bank alert Trekk can't read is filled in for Review and never confirmed by the model, because it once read a declined payment as spent. An amount or name must occur in the alert, and an explanation may only use numbers it was given. About 60 quick calls use up the quota, so it works in batches of 8 and rests 5 minutes.
- **Data.** Database version 3: every record is a JSON row in `records`, with the cloud's column names (`Kinds` in `Records.kt`). Columns this version doesn't know are kept. `onUpgrade` must keep existing data. `Book` is the whole store in memory; every write goes through `Store.write`, which also queues the upload.
- **Stack.** Kotlin, Compose, Android's own SQLite and HttpURLConnection. No Room, no Supabase library. INTERNET is only for the login and sync. **ML Kit is the one third-party library** (text recognition for receipts, `genai-prompt` for Gemini Nano), because Android has neither of its own. Both run on the phone; the manifest removes its usage-reporting services, and they must stay removed. APK is arm64 only, minimum Android 10.
- **Keep rules in step.** `Android/app/src/main/java/com/amiryzat/trekk/domain` ports `Trekk/Domain`, and `LoanDraft.kt` ports the sums in `LoanPlanForm.swift`. Change parsers, OTP words, keyword lists, brand names, PayLater rules and money maths in both.
- **Tests.** 109 unit tests at 0.11.7, plus SharedBillTest and SplitReceiptTest, and emulator tests (a few need a login): `StoreTest` (writing, upgrading, two-phone sync against a pretend server), `SpacesTest`, `LoginTest` and `LoginPagesTest` (accounts and the sign-in pages, with `PretendServer`), `AiStoreTest` and one class per feature. `SyncLiveTest` needs a throwaway email login: insert one with SQL and delete it afterwards. `UsernameLiveTest` (`-e usernames yes`) makes and deletes its own accounts and switches airplane mode on and off.
- **Emulator tests never touch the phone.** `connectedDebugAndroidTest` runs on every connected device and uninstalls Trekk afterwards. Run `adb disconnect` first and set `ANDROID_SERIAL=emulator-5554`.
- **The phone gets a release build (since 0.9.12).** `install.sh` installs `assembleRelease` and has Android compile it at once, because a debug build made the cards lag. It is signed with the same key as the debug build, so either updates the other and keeps the data; never change that key. No code shrinking, because logos are found by name. The emulator tests still use the debug build.
- **Installing without a cable.** `cd Android && ./install.sh` builds and installs over Wi-Fi (tested on the Xiaomi 15T: about 20 s). The phone needs the same Wi-Fi and Wireless debugging on, which a restart switches off. Running it once with the cable switches it on again and saves the phone's address in `.phone` (git-ignored).
- **Debugging on the Xiaomi.** The user's bank app refuses to open while developer mode is on. The user accepts that for now (23 December 2026) and wants updates over Wi-Fi, so leave developer mode on. Developer mode alone isn't enough: Wireless debugging is a separate switch. If the phone can't be reached, send the APK as a zip file (the APK is over the 30 MB limit); opening it on the phone updates Trekk and keeps its data.
- **`fakebank/`** is a test tool that posts made-up alerts as "Ryt Bank TEST", "TNG eWallet TEST" and "MAE TEST". Never install it on a phone with real data.

```
cd Android && export ANDROID_HOME=~/Library/Android/sdk
./gradlew :app:testDebugUnitTest :app:lintDebug :app:assembleDebug
$ANDROID_HOME/platform-tools/adb install -r app/build/outputs/apk/debug/app-debug.apk
```

### Signing in, Profile and transfers across phones

- **Who is using Trekk (build 98, Android 0.10.1).** `SyncEngine.person` is the only source: `nobody`, `withoutUsername`, `signedIn`, `expired`. `AppView` (RootView.swift) shows the sign-in page for the first two and Home for the rest, so nobody gets to Home without an account (the user, 26 December 2026). After Sign Out and Delete Account the same page returns. An expired login keeps Home open and opens the page from Profile and Backup & Sync (`wantsLogin`), where the last link says "Not now". Never build a second place to sign in, and never bring back a guest mode.
- **Sign up (build 100, Android 0.10.3).** Three pages with a progress bar, as the user asked: email (then the code, once codes are on), password, username. The password is kept in memory between the pages and never stored. While no codes can be sent, `checkIsFree` asks the server about the address and the account is made with it unconfirmed.
- **Sign-in page (build 104, Android 0.10.6).** The first page is the sign-in form itself, as in the screenshots the user sent of Belanje (26 December 2026): the moving logo, the title, both fields, "Forgot password?" on the right, the button right under them, "or continue with" and Google as a square, then the link to the other page. Sign up keeps its three pages, its bar and the username. `LogoDots` (Domain, ported to Kotlin) works out every dash from the time alone; `LogoDotsView` only draws. While the keyboard is open the logo and Google make room, so that the fields, the button and the link stay above it: before build 97 the keyboard hid the link, and people ended up as guests. The main button is one view on every page and glides to its place. On iPhone the page follows the keyboard itself (`keyboard`), because with the automatic avoidance the button overshot. Don't disable the fields while busy: that closes the keyboard. No tagline, reassurance or other text nobody needs: the user had to ask twice. Google's logo is never recoloured and never sits on orange.
- **From the login into Home (build 107, Android 0.10.9).** `isWaiting` (Kotlin `flying`) shows the logo alone in the middle; `leave()` (Kotlin `leaving`) takes it away. Home is built behind the finished logo and nothing is built while it moves. The page changes only while it can't be seen (`isBehind`, `Before.settled`), or its form flashes. The page's background must not come back while it leaves (`home` stays open until someone has to sign in), or Home turns pale for a moment. On iPhone it waits up to 8 s for "Save Password?" to close. The sums are in `LogoDots`, in both apps.
- **Connecting Google (build 108, Android 0.10.9).** iOS refuses to open a login page (error 3) until Trekk is in front again after Face ID. Waiting for `isInFront` wasn't enough on the user's iPhone, so `SyncEngine.answer` asks again every 250 ms for up to 15 s (`patience`), for Google login too. Each refusal is in the system log, category login. Only a real cancel is silent; a page that never opens gives `pageRefused`. After connecting, `adopt_google` always runs, because the server refuses and disconnects a Google account whose address another account has proven.
- **Mistakes stand under their field (build 104, Android 0.10.6).** Red, on the left, right below the field they are about, never centred above the button (the user, 26 December 2026). `mistaken` decides which field that is. Typing clears them, but only typing: a change Trekk makes itself must not (`typed`).
- **Code page (build 104, Android 0.10.6).** `CodePage` and `CodeField`, for sign up, reset and Verify Email, after a picture and a screen recording the user sent. A ring moves along six boxes as digits rise in; full, they flow together into "Verifying", which turns green or opens again in red and drops the digits. One real, invisible text field lies on top, for pasting, the code the phone offers and screen readers: never make six fields. Stages wait for each other, so a quick answer doesn't cut the animation. On iPhone each box needs its `.geometryGroup()`, or its digit runs ahead of it. The address is shown in full, so a typo is noticed.
- **Email steps** (sign-up with a code, changing the email, connecting Google) show when `login_options` on the server says that codes can be sent. That is on since 26 December 2026: `supabase/setup-login.py` was run with a Gmail address of the user's. Never delete that Gmail's app password "Trekk": all codes and resets would stop. `-trekk.login.emailCodes YES` shows them in a simulator. The step that waits for an email survives a restart (`WaitingCode`).
- **Verify (build 102, Android 0.10.5).** `startVerifying` asks `login_options` at that moment and sends nothing while codes are off. The time of the last code is kept with the user id it was for (`trekk.verify.sent`), so coming back from the mail app doesn't send another, and never the code. The right code ends in `adopt_email`. While it asks, only the word Verify becomes a spinner: dimming the page or removing the old message made everything jump (build 105).
- **Forgot password.** Supabase answers 200 and sends nothing when no login has the address, so `sendReset` first asks the function `username` (`reset`), and the reason stands under the email (build 106). An address that was only typed never gets a reset: with a typo, a stranger would get someone's account. A link (PKCE, `onOpenURL`) or a code gives a login that is only used to set the password and then ended. A link nobody asked for on this phone is ignored; one that fails doesn't remove the stored verifier, because the newest email must still work.
- **Password field.** `PasswordField` is the only one, over UIKit: SwiftUI's SecureField empties itself at the first key after it gets the keyboard back. A strong password filled in by iOS is black until the text is set again. New passwords have 8 characters or more, as the user asked, and no other rule; common ones are refused (`PasswordRules`). With an email filled in, iOS offers a strong password instead of the keyboard, so a UI test has to close that sheet first.
- **Apple login** is prepared and hidden. It needs the paid Apple programme, so a signing change: ask first.
- **One Profile page (build 110, Android 0.10.10).** The user didn't want to go through two pages to see their own details. `ProfileView` holds the picture and `AccountSection` (AccountSecurityView.swift) the rest; on Android `ProfilePage` in AccountScreen.kt with `ProfileTop`. Never split it again. An expired login keeps the page open and shows Sign In instead. Everything fits on the iPhone above the tab bar without scrolling, and the space of the sign-in methods is reserved while they load, so the buttons below don't move under a finger.
- **Delete Account and Sign Out** are side by side and the same size, Delete on the left and Sign Out on the right, as the user asked (build 111, Android 0.10.11). Only colour tells them apart: Sign Out orange, Delete Account grey. Deleting asks first, then the phone's own unlock.
- **Profile** is a synced record like the others (`profiles`, id `UUID(stable: "profile")`), so a name or picture change needs no login. On an account's first download its own profile wins over the phone's. Pictures are 320 px JPEG. Changes to the login ask for the phone's own unlock first. Passwords are never stored or logged.
- **Password login** is offered only while Supabase's Email provider is on. New accounts are made with Google, an email, or a username through the Edge Function `username` (see `supabase/README.md`).
- **Usernames (build 93, Android 0.9.17).** The server's table `usernames` decides who has a name; `profiles.username` is the copy every page shows. Logged in, `saveUsername` reserves a name before it is written to the profile. `checkUsername` runs once per start and login, after a good sync: the reserved name wins, a name typed before logging in is reserved, a taken one is removed and asked again, and without any Trekk asks once. Older free-form names stay until the user picks another. A field with "@" is an email, anything else a username. An account without a confirmed email has the email "" in both apps; only `nil` means logged out. The address typed at sign-up is `typedEmail`: it is shown as "Not verified" and signs in, and nothing else may rely on it.
- **`OwnTransfers`** (Domain, ported to Kotlin) pairs an alert Trekk can't read with the other bank's alert. The second bank is the proof, so nobody confirms it. It never touches shop payments, and two alerts Trekk can read stay with `TransferMatcher` and `CrossPhone`. It runs after every alert, sync and opening. The leftover alert is discarded, not deleted, so its text stays for the parsers.
- **QR to yourself.** A QR payment is one half of a transfer only when it goes to the user's own name (`OwnTransfers.isMove`); any other QR payment is a shop. The names come from past transfers (`ownNames`), so the first QR payment to yourself, before any transfer was ever paired, is still logged as an expense and an income.
- **Payments that name nobody (AEON).** "You have performed a transaction amounting to RM…" says neither how nor to whom, so it is logged as an expense and becomes a transfer only when the same amount arrives in another account within 10 minutes and the sender is the user or isn't named (`OwnTransfers.fits`). A shop payment can still be paired by mistake when the other bank doesn't name the sender.
- **Fuel holds (build 75, Android 0.8).** Setel holds a round amount and the bank reports the hold as the payment. Setel's own alert ("You've paid RM7.1 using your bank card") corrects that row: `FuelHold`, ported to Kotlin, run by `settleFuelHolds` wherever `pairOwnTransfers` runs. If Setel's alert comes first it waits in Review, filled in. A corrected row carries `FuelHold.doneReason`, so nothing smaller overwrites it. Setel must be in the iPhone's notification automation: the user has Setel only on the iPhone.
- **Promotions and notices (build 89, Android 0.9.13).** `AlertNoise` (Domain, ported to Kotlin) decides about an alert no parser can read, in this order: one like it was brought back or converted → Review; no amount → dropped, not stored; it asks to approve a payment → put away; it says money moved → Review; promotion words → put away; like a dismissed one → put away; else Review. "Put away" is `discarded` with a reason that starts with `Filtered:`. Those are listed for 30 days under Review Inbox → Filtered alerts, with Bring Back to Review. Dismiss as Noise is the lesson, so there is no model and no background work: both phones learn from the synced rows. `filterReview` also cleans what is already in Review, on opening and after each dismissal. When a rule changes, keep "money moved" before the promotion words: a shop can be called Gift Shop.
- **Late halves.** After a sync, an Android notification that showed one half is replaced by the transfer's (`Notices.refresh`). The iPhone's isn't.
- **Clocks.** A change to a row last edited by a phone whose clock is ahead is stamped `row's edit time + 1 ms`. With plain `now` it looks older, the cloud drops it, and a transfer turns back into an expense or a merged account's payments are left behind. Android does this in `Edit.put` and `Edit.remove`.

### Planning, people and reports (build 76, Android 0.9)

- **Storage.** New kinds of record are `SyncedItem`s in one synced table, `items` (`kind` + JSON): template, filter, debt, split, trip, reminder, asset, moneyPlan. New fields on old records go in their `extra` JSON (`Extras.swift`, `Extras.kt`). Keys are the Swift property names, dates are seconds since 2001, ids are uppercase and empty values aren't written. A new kind or field needs no migration, only the same name in both apps.
- **Totals.** Use `spendingSen` / `incomeSen` on a transaction (Kotlin `Ledger.spendingSen(t)`, `t.counts`), never `amountSen` with a type check. `extra.leftOut` rows move a balance and count as neither.
- **Budgets** can be daily, weekly, fortnightly, monthly or yearly, one per category. Alerts at 80, 95 and 100% are remembered per phone. Monthly Report and the widget use monthly budgets only.
- **Savings goals** can have a deadline and automatic saving, which only raises the saved amount.
- **Recurring.** Bills (fixed or changing amount, optional end date), any repeat cycle, and transfers between own accounts. Read `isRunning`, never `isActive`: non-monthly items and transfers are stored inactive with `extra.active`, because older versions would post them monthly. An automatic bill with an end date is stored as When I tick it with `SubscriptionExtra.automatic`, for the same reason. Repeating transfers aren't in the cash forecast.
- **Reminders** are items. The iPhone schedules the nearest 64.
- **Renewing the iPhone app (build 87).** A free Apple account signs for 7 days, then Trekk stops opening. `RenewReminder` reads the end date from the app's own `embedded.mobileprovision` and plans one notification at 9:00 on the day before, each time Trekk starts. The user doesn't want to renew by hand, so the Mac does it: a LaunchAgent (`com.amiryzat.trekk.renew`, made by `./install-iphone.sh schedule`) runs `./install-iphone.sh auto` every hour and on waking. It does nothing until 3 days are left, then installs `main` again as soon as the phone can be reached. It skips a tree that isn't a clean `main`, so don't leave the folder on a branch. Xcode reuses its saved profile while that is valid, so the script puts one that ends within 3 days aside and Apple gives 7 new days, with the same certificate. `.iphone-ends` (git-ignored) holds when the installed app ends; the log is `~/Library/Logs/trekk-renew.log`. The reminder only comes when all that failed. Android has no such limit.
- **Bill Splits (build 120, Android 0.12.0).** Read BILL_SPLITS.md before changing this flow. SharedBill and BillPayment use separate synced items (Kotlin BillSettlement). A groupID purchase moves the actual contribution and counts personalSen once. When another person paid, an accountless expense counts the personal share. A repayment involving the user moves money with leftOut set. Other people's payments have no ledger row. Protect these links from notification pairing, loan matching, editing, deletion and duplication. The earlier split kind stays in history and keeps its original rules.
- **Who Owes Who and legacy Bill Split.** Their money never counts as spending or income, except a friend's refund, which lowers spending to the user's own share. What is owed is worked out from transactions, so editing or deleting a row updates it. While friends have paid, the expense can't be deleted or change type. Repayments without an account are stored inside the debt: two phones adding one before they sync keep the later only.
- **Trips** total the spending in their dates, plus payments added and minus those left out.
- **Entry.** Templates fill the form and never save by themselves. A sentence (English or everyday Malay) is read on the phone by rules. Categories have optional subcategories and Need or Want.
- **Statement Import** reads PDFs or screenshots without any bank's format. Every row is checked before saving, likely repeats start unticked, and the file isn't kept. Android below 15 can't open a password-protected PDF.
- **Reports** export CSV and PDF. The health score uses only the parts that have data.
- **App Lock** is local to each phone. Payments are still logged while locked. Android blocks screenshots while it is on and hides the widget's amounts.
- **Instalments already logged.** Ticking or recording an instalment offers a logged expense of the same account and amount within 7 days. Undo unlinks it (`extra.matchedPayment`). `Duplicate` must clear that field.
- **Repeated iPhone alerts can still log twice.** Dropping them could hide a real second payment.

### Backup & Sync (iPhone build 69, Android 0.2 and later)

Login and sync, backed by Supabase. An account is needed since build 98. Setup and database rules: `supabase/README.md`. **Google login is switched on (23 December 2026). Amvx and the Xiaomi 15T are logged in to the same account, and what is added on one arrives on the other.** Google's app is in Testing, so only listed test users can log in.

- **Local first.** SwiftData and SQLite stay the full stores and the UI reads only them. Saving never waits for the network. Nothing is queued or sent until someone logs in.
- **Queue.** `Repository.commit()` writes one `SyncChangeModel` per changed record in the same save (Android: `outbox`). Any new write must go through `commit()`, or it won't sync.
- **One pass** (`SyncEngine.pass`, `Sync.sync`): download children before parents, apply, tidy up, upload parents before children. Runs 1 s after a change, on opening, and every 60 s while open. A bank alert logged in the background uploads too.
- **Conflicts.** The newest edit wins. An account or category deleted on one phone but used on another comes back.
- **Merging.** Duplicate categories and same-name accounts of the same provider become one (the older stays); same name, other provider gets a number. Every rule must pick the same survivor on every phone.
- **One payment, two phones** (`CrossPhone`, ported to Kotlin): automatic logs only, same account and amount within 5 minutes, different `loggedBy`. Same shop counts once; different shops go to Review. Two halves of a transfer seen by different phones are paired.
- **Generated payments** use `UUID(stable:)`, so two phones that record the same bill make one row.
- **One space per person (build 97, Android 0.10.0).** `Spaces` keeps a store and settings per account. The word guest in the code means data recorded without an account, which was possible until build 97. The store from before is space "" and was never moved; others are in `Application Support/Spaces`. Switching changes one stored value (`trekk.space`), and nothing is erased by signing in, signing out or switching. A space is found by user id; the same email counts only for the space that is open and not signed out. Settings that belong to a person go through `repository.defaults`, those of the phone (appearance, App Lock, hide balances) through `repository.device` or `.standard`. Work that waits must check that its repository is still the open one. Known limit: if an account is deleted elsewhere and made again while this phone is signed out, its old space can't be opened.
- **Data from before there was an account** stays apart. After a login Trekk asks whether to copy it (`takeOver`), and Backup & Sync offers it later. Deleting the account clears the cloud, turns the phone's data into such data and opens the sign-in page.
- **Alert text.** The words of a bank alert are uploaded only while it is in Review or dismissed. Confirmed rows send null, and a null from the cloud never clears the phone's text. Rows confirmed before build 97 still have theirs in the cloud.
- **Sign Out.** Asks once, uploads what waits, and signs out in any case: the queue stays in that person's space and goes up at their next login. `trekk.signedOut` keeps the login page in front, also after a restart, and is set before the session is dropped. Which bank app belongs to which account isn't in the cloud, so Android keeps it in the space. Reminders, budget warnings and the widget's amounts stay quiet meanwhile, and bank alerts are still logged, as with App Lock. An expired login never sets the flag.
- **A question that is closing has already cleared its state** on iPhone, so its button must carry what it needs.
- **Edit times matter.** A new row's `edited_at` equals its `created_at`, because `loggedExpensesNeedingCategory` uses that to find unedited rows.
- **No packages for login or sync.** Login (PKCE in the browser) and table access are plain HTTPS in `CloudClient.swift` and `Sync.kt`. Sessions live in the Keychain and the Android Keystore.

### What is NOT done yet

| Phase | Feature | Notes |
|-------|---------|-------|
| 2 | Bank notification coverage | Ryt Bank, GXBank and Touch 'n Go log supported formats automatically. Maybank logs money received and Scan & Pay (build 72); its other alerts go to Review. AEON Bank logs DuitNow transfers received and payments (build 74); its payment alert names nobody, so those expenses have no merchant or category. Unrecognised formats from a configured provider go to Review Inbox, unless they are promotions or notices. Bank Islam has no parser and needs real anonymised samples; until then its alerts go to Review unless they pair as a transfer. |
| 2 | Automatic account selection | Bank alerts use the first account matching the provider. Apple Pay falls back to the first Trekk account when the Wallet card name cannot be matched. Both can assign a transaction to the wrong account. |
| 3 | Transfer pairing edge cases | Pairing requires opposite alerts for the same amount across owned accounts within 10 minutes. A missing or late alert can leave a standalone expense or income. A late alert can also pair with the wrong leg of a back-to-back same-amount transfer. Ambiguous matches go to Review Inbox. |
| 3 | General duplicate detection | Same-channel repeats can still log twice. The existing Apple Pay and bank card-alert check is cross-channel only and uses the same account and amount within 5 minutes. Provider-reference matching and review of suspected duplicates are pending on `main`. The `feature/duplicate-detection` branch is unmerged. |
| 3 | Refund linking to original expense | Confirmed refunds already reduce spending. The data model supports a link, and the app still needs a way to select the original expense. |
| 4 | Receipt/screenshot scanning (VisionKit + Vision) | Implemented; receipt accuracy and phone verification pending |
| 4 | AI extraction (Foundation Models) | Not started |
| BNPL | Instalment payments from bank alerts | Trekk asks, it never links by itself. A payment split over several plans, or one whose logged amount differs, is not offered. Automatic plans still record their own payment, so a bank alert for it logs a second one: use When I tick it or Reminder only there. |
| Plans | iPhone widget | Android has one. The iPhone's needs an App Group, so a signing change: ask first. |
| Plans | Left out on purpose | Tax, business mode, shared household, other currencies. |
| BNPL | Provider rates | Only SPayLater and TikTok have sourced rules. TikTok's buyer fee reading still needs a real checkout. |

## Git workflow (all agents: Claude Code, Codex, others)

- **Work only in this folder** (`/Users/amirv/VsCode Project/Trekk`). Do not create git worktrees or copy the repo; changes made elsewhere do not show in the user's Source Control and drift from `main`.
- **Start from current `main`.** First run `git status` and `git branch --show-current`. If the tree has uncommitted changes you did not make, stop and ask. Otherwise `git checkout main`, then `git checkout -b <type>/<short-name>` (one branch per feature or fix). Never continue on an old feature branch for new work.
- **Read before you build.** Read this file, then the files you will touch. The UI here is the glass/bloom design described in "UI decisions". Do not restore older styles (Montserrat font, Stitch layout, gradient cards).
- **Test by risk** (the user, 25 December 2026). Skip tests for small UI changes, text changes and simple fixes: build, install, and let the user check. For complex features, critical functions (money, parsing, sync, stored data) and anything likely to break something else, test the parts it touches and what depends on them, not the whole app. Decide this yourself, and don't spend long on what the user can check in a moment.
- **Ship when the tests a change needs pass** (the user, 24 December 2026). No approval or phone check is needed first. Bump the versions (`CURRENT_PROJECT_VERSION`, and `versionName` and `versionCode` on Android), update every relevant Markdown file, including `VERSION.md` and the project handoff, commit, merge to `main` with `--no-ff`, push to `origin/main`, then install on both phones with `./install-iphone.sh` and `Android/install.sh`. Follow any explicit instruction to hold. Never rebase or force-push `main`.
- **Test your own work, on simulators and emulators only.** Both phones hold the user's real data: never erase or uninstall Trekk there, and never run tests on them.
- **Installs come from this folder**, never from another one. If a build or install fails, fix or report it; if a phone is locked or offline, say so.
- **Report honestly.** Say which files changed, that the build and install succeeded (or what failed), what you tested, and a short checklist for the user to test by hand. The rule "never claim something works unless it was run" still applies.

## Stack

Swift 6.4, SwiftUI, SwiftData, Swift Testing. Minimum iOS 27.0. No third-party packages (the official Supabase clients are allowed if ever needed; the Android app uses ML Kit for receipt text). Financial data may go only to Trekk's Supabase project, and only after the user logs in; that includes raw notification text after OTP/TAC filtering. No analytics or cloud AI.

## Typography

- App text uses the system font (San Francisco). No bundled fonts. Access it through `Theme.font(_:weight:)`.
- When adding UI text, use `Theme.font(_:weight:)` so typography stays consistent and scales with its text style.

## UI decisions

- **Appearance.** Dark is the default. More → Appearance shows the active mode and switches between Dark and Light. RootView saves the preference locally under `trekk.appearance` and applies it to the window and sheets. Use the adaptive tokens in `Theme.swift` for surfaces, text, badges, charts, and status colors.
- **Appearance switch (build 115, Android 0.11.3).** `AppearanceSwitch` in More, after a recording the user sent: the knob takes the new look and picture at once, then slides over while the moon and the sun change places and the pill fades. The rest of the app changes without an animation, and the whole row is the button. On iPhone each picture needs `.animation(nil)` and `.geometryGroup()`, or the old one fades where it stood.
- **Canvas (build 113, Android 0.11.1).** Every page has the same neutral canvas (`themedScroll()`, forms `themedForm()`): #181818 with #242424 cards in Dark, #F5F5F5 with white cards in Light. The user had the orange glow in the corner removed; never bring back an orange or other decorative background. Gradients stay only where they belong to a thing: account cards and charts.
- **Card surfaces.** The shared `.card(radius:)` draws a flat, solid surface with a subtle hairline border. Native navigation controls keep their system glass treatment.
- **Colour tokens (build 113, Android 0.11.1).** Colours live only in `Theme.swift` and `ui/Theme.kt` (`Palette`), named by their job and with the same values. A new brand colour changes only `Brand` there. `ThemeTests` and `PaletteTest` measure every pair the app uses, also with more contrast switched on: 4.5 for text, 3 for icons, controls and charts. Add a new pair there. What stands on orange is `onAction`: dark text in Dark, white in Light, never white on the bright orange. A word on its own tint uses `tint()`. Placeholders are `muted`, never fainter. Elevated surfaces are #303030, because #2D2D2D could hardly be told from a card.
- **The system's grey is too pale (iPhone).** Section headings, footers, `LabeledContent` values and the text of empty pages take `Theme.muted`. `Section("…")` does it by itself (Theme.swift); in a `header:` or `footer:` closure and in the description of a `ContentUnavailableView` write it. Don't set two foreground styles on a whole form: buttons in it lose their orange.
- **More contrast and large text (build 113, Android 0.11.1).** Increase Contrast (iPhone) and the contrast setting of Android 14+ give stronger text, accents and borders. At the accessibility text sizes (Android: from 1.5 times) a `CardRow` puts the amount under the title. Words that can't grow in their place, such as the days of the trend, stop at a limit (`TextStyle.capped` on Android).
- **Chart accents.** The Spending Trend uses a thinner, unshadowed line and an area fill that fades to clear in Light. Dark keeps its original stroke, fill, and glow.
- **Home and Transactions only get the one-card-per-group look.** Home "Recent Activity" shows five rows in one glass card with a `View >` link in its header. Transactions shows one glass card per day, with faint inset dividers. Both use `TransactionRow` with `compact: true` and `smallText: true`. Home keeps the short date in the row subtitle.
- **Do not stack glass rows.** Separate glass list rows each draw their own bright rim, which shows as hard lines between rows. Put the whole group in one list row instead.
- **Row titles (build 79, Android 0.9.4).** `rowTitle` (Kotlin `title`) joins the note and the merchant with " - ", using only the ones that are filled in. The category is the title only when both are empty. Never put a word in a title or a field that the user removed.
- **Merchant and note suggestions (build 79, Android 0.9.4).** `PastDetails` (Domain, ported to Kotlin) offers up to five earlier merchants or notes of the same kind of transaction while that field has the keyboard. Picking one fills in that field only. On iPhone they sit just above the keyboard, because the form scrolls only the field itself into view.
- **Transaction rows (build 73, Android 0.6).** A transfer is titled `From → To`, never with the payee (it is the user's own name); its note, if any, goes before the date. Every row is two lines. The amount column is at least 80 pt wide on every row, so amounts line up and long titles stop at the same place. Only transfer titles shrink (to 80%) before they are cut.
- **Transactions is a page, not a tab (build 112, Android 0.11.0).** The user asked for this after seeing the app Wallet, with the words "our own way and component". Home's `View >`, More → Transactions and an account open it, and swiping back returns. It covers the tab bar on both phones and has its own + (see "Transactions over the tabs"). It opens on This month, and the ring and the list always show the same payments. From one account it opens on all time.
- **Transactions over the tabs (build 117).** The user found the tab bar in the way there, and tapping Home from another tab brought Transactions back instead of Home. On iPhone it opens through `PageOverTabs` (RootView.swift), a see-through navigation of its own over the `TabView`, so the bar never leaves or comes back: it is simply under the page. Never hide the bar on a page pushed inside a tab: it returns only after the swipe has ended and jumps in. Never put the `TabView` inside a `NavigationStack`: Goals, Statistics and More lose their navigation bars. `hideTabs` keeps screen readers off the tabs behind; `.accessibilityHidden` and the flag on the controller's own view do nothing. The panel rises 250 ms after the page starts to open (Kotlin `rises`). The other iPhone pages keep the tab bar.
- **Period panel (build 112, Android 0.11.0).** `PeriodPanel.swift` / `PeriodPanel.kt` is the one place to choose dates and filters, on Transactions, Statistics and the pages behind its cards. Since build 122 and Android 0.12.2 the From and To dates match the semibold calendar label. On iPhone the native compact picker still handles taps and VoiceOver under a noninteractive label. Three pages are swiped between: last days, calendar (arrows and a menu), own dates. Each remembers its own choice and applies it once it has arrived, because building the list during the swipe drops frames. Pulled up, it shows `FilterOptions`. The rules are in `Domain/PeriodBar` (ported to Kotlin). Everything that moves is state inside the panel, so the page behind isn't rebuilt; the filters are built once after the page has arrived. One gesture decides once per drag whether it goes sideways or up. On iPhone the filters are a `ScrollView`, because VoiceOver still reaches the rows of a closed `Form`, and the open panel hides the page behind from VoiceOver instead of being `.isModal`: with the keyboard open, that trait took the Filters button away from UI tests. On iPhone each tab reports the panel's height (`PanelRoom`) so that the "Logged" bar sits above it: Transactions reports its own room (`PageOverTabs.room`).
- **The panel's movement on iPhone (build 127).** The user found it jittery. `PanelMotion` draws it with a display link at up to 120 Hz, and only the small modifiers that place, fade and dim read its frame, so the header with its date pickers isn't built again for every frame. It moves as one picture (`transformEffect`); with `.offset` each text snaps to whole pixels by itself. Its spring has no bounce, unlike the cards' (`DeckSettle.spring`), and the drag counts from where the gesture began. `onOpen` waits until it has stopped.
- **The panel and the tabs (build 116, Android 0.11.4).** The user disliked that it vanished with its tab. iOS swaps tabs in one frame, so `PanelSwap` (RootView.swift) lets the tab the user goes to draw the old panel once more (`LeavingPanel`, from the `PanelLook` it reports) while that slides down behind the tab bar. The real one waits below (`panelIsDown`) and rises on return. It must go down in the same moment as the tab changes: iOS doesn't update a pushed page while its tab is hidden, and it flashed in place on return. A page that lies over it reports nothing (`isShown`), or its panel would appear in the next tab. Tabs change only through `go(to:)`. On Android the Statistics tab lies above the others and fades its page and slides its panel separately (`LocalTabChange`, `tabFade`). Left open, it comes back closed, with its filters kept.
- **Filters in the panel (build 114, Android 0.11.2).** The user found the chips of every bank and category cluttered. Only the four types stand open, equally wide. Accounts, Categories, Amount, Sort and Saved filters are rows of one list that say what is chosen ("All", a name, "3 chosen") and open in place, one at a time, into two aligned columns with a tick. Closed, it all fits without scrolling. Going down, the panel folds them again (`PanelCloser.closed`). There is no filter button beside the period, as the user asked: the panel is pulled up, or its handle tapped. The handle is called Filters for screen readers and UI tests; keep that, it is their only way in.
- **A filter choice stays on one line (build 115, Android 0.11.3).** "Entertainment" broke in two on the Xiaomi (about 394 dp wide). With larger text the choices stand in one column instead of two.
- **Statistics (build 112, Android 0.11.0).** A card each for Balance, Spending, Income and Cash Flow, and the bars; each card opens its page, which shares the filter. `Statistics` (StatisticsView.swift) makes all figures from one filter with `Report` and `BalanceHistory`. The balance follows only the chosen accounts and is "—" when it isn't known that far back. It respects Hide balances. CSV and PDF are in its Share menu. Don't bring back a Reports page.
- **A Statistics card opens into its page (build 115, Android 0.11.3).** The user sent a recording of a card that grows. iPhone: the system's zoom (`.matchedTransitionSource`, `.navigationTransition(.zoom)`), which also closes when the page is pulled down at its top. Android: `ui.push(from:)` with an `Opener` (Ui.kt); it waits two frames before moving, or building the page uses up the movement. Going back shrinks into the card. The charts then draw themselves once: `ChartDrawing` (Domain, ported to Kotlin) holds the times, `DrawnIn` (Kotlin `drawnIn`) runs them. The scale is fixed meanwhile, so the bars grow and not the axis. With Reduce Motion the charts are there at once.
- **Rolling numbers (build 124, Android 0.12.4).** After a recording the user sent: a number that follows a filter, a search or a period uses `RollingText` (both apps), never a plain text, or iOS fades the old and the new number through each other. Each digit is a wheel, up when the number grows and down when it shrinks; words change at once and slide. `NumberRoll` (Domain, ported to Kotlin) has the rules and starts from what is on screen, so typing quickly doesn't jump. In a `CardRow` it is `rolls`, off by default, so transaction rows stay plain. Home's cards and trend don't use it. A text on several lines, or one without a number, just changes; so does everything with Reduce Motion. On Android the drawing must stay before `layout` in the modifier, or a number that gets shorter is drawn too small.
- **Category ring (build 125, Android 0.12.5).** The user asked for charts in the categories' colours and to touch them. `CategoryRing` (both apps) is the only ring; `RingMath` (Domain, ported to Kotlin) says which part is under a finger and how dark a colour must be on white. `RingChoice` holds the picked name and only the ring and `ReportBars` (Kotlin `BarsCard`) read it, so the page isn't rebuilt. A tap picks, tapping again lets go. On iPhone a finger has to rest 0.18 s before it goes from part to part, on Android it moves sideways, so that swiping up still scrolls. The legend on Transactions still filters. The bars are drawn in a `Canvas` over invisible marks, which keep the scale, the touch and VoiceOver. A part that stands for several categories is grey. `Theme.categoryIcon` (Kotlin `category`) is the one colour for icons and charts: never `chartColors` for a category.
- **Big figures (build 115, Android 0.11.3).** The top card of a Statistics page has the label, the big amount under it and then the note, all on the left (`FigureRow(large:)`). Smaller rows keep the label left and the amount right. The user found big amounts on the right confusing.
- **Android page header (build 115, 0.11.3).** A page has a round back button and a centred title, as on the iPhone (`Bar` in Parts.kt). Forms keep theirs.
- **No swipe-to-delete on Home or Transactions** (a card is one list row). Delete is in the menu of a held row, or the Delete button in the edit form. In a card that is one row of a `List`, use `HoldRow` (Theme.swift), never `.contextMenu`: the list makes one menu for the whole card, and until build 127 Home's Delete took the first payment, whichever was held. In a `ScrollView` (Transactions, the accounts list) `.contextMenu` is right.
- **Forms stay original:** `TransactionFormView`, `AccountEditView` and the category form use `themedForm()` (solid `Theme.background`) with `Theme.card` rows. No glow, no glass.
- **Account cards (build 83, Android 0.9.9).** One card everywhere (`AccountCard`: Home, the accounts screen, the editor): near-black with a glow in the bottom right corner, logo, name, kind, balance, and this month's income and spending. It looks the same in Dark and Light. My Cards on Home is a right-peeking stack; both apps use the same spring (stiffness 280, damping ratio 0.86), and swiping back brings the previous card in over the stack.
- **Logos, designs, icons.** `CardStyle` (Domain, ported to Kotlin) holds the lists. The choice is in `AccountExtra` (`logo`, `design`, `icon`) and syncs. Nil follows the provider; logo `none` is the plain icon. Ids are stored: never rename or reuse one. The 41 pictures are the institutions' own app icons (`Assets.xcassets/Logos`, `res/drawable-nodpi`), added at the user's request; a test checks that each logo has one. They are trademarks, so think again before publishing Trekk. On an existing account a logo never changes the provider, because that decides which bank alerts belong to it. In the editor these are **Provider** and **Logo** (build 85, Android 0.9.11): the user found "Type" and "Bank or e-wallet" confusing, so keep both names.
- **Accounts screen.** A wallet stack (`AccountWallet`, Kotlin `AccountScreens.kt`) or a list, remembered per phone. Tapping a card opens it with its actions and latest payments; holding one moves it. Sorting writes the user's own order. A new account can take its opening balance from another one, saved as a transfer in the same save.
- **Empty pages (build 107, Android 0.10.9).** An icon and one short title, nothing else (build 118, Android 0.11.6): the user had the explanations and the Clear All and Show All Time buttons removed, and will say so when they want a message somewhere. Never add one unasked. `emptyPage` (Theme.swift, Parts.kt) puts the message in the middle of a page, `belowCards` (Kotlin `emptyBelow`) in the middle of the room under a card. One page has one button for adding a thing: Accounts' is on the page, Debt's is in the Loans & BNPL card, and Debt's toolbar only records a payment.
- **The list's amounts (build 89).** The balance is headline size and nothing in `AccountRow` shrinks; from the second largest normal text size the amounts go under the name. `.minimumScaleFactor` together with `.layoutPriority` on a stack made iOS draw the balance tiny even with room to spare.
- **New transactions bar (build 89, Android 0.9.13).** `LoggedBar` says how many payments were logged by themselves since the user last looked, for 8 seconds of really being seen; a swipe down or Review ends it. `LoggedNews` (Domain, ported to Kotlin) decides what is new. What was seen is kept per phone (`trekk.logged.since`, `trekk.logged.seen`) and nothing from before the first start counts. On iPhone it is not `tabViewBottomAccessory`: when that left, a page scrolled to its end jumped, and it can't follow a finger.
- **Hide balances** is per phone (`trekk.hideBalances`) and covers the cards and the accounts screen, also for screen readers. The other totals on Home still show.
- **The iPhone deck has no `withAnimation` (build 82).** A `TimelineView` asks `DeckSettle` for the position of every frame. With `withAnimation`, any plain state change at the same moment (the end of a gesture is one) cancelled the spring, and a caught card jumped. The UI tests don't notice a missing animation, so record the screen after changing the deck.
- **Movement (build 77, Android 0.9.2).** Use `.buttonStyle(.press)` (Theme.swift) instead of `.plain`, so everything answers the finger. A gesture starts from where the thing is on screen, even while it still moves (`DeckSettle` on iPhone, `drag.value` on Android). The finger's own movement gives a swipe's direction and where it is heading decides whether the card changes; keep both apps the same. Anything that slides needs a Reduce Motion version on iPhone.
- **Logo (build 78, Android 0.9.3).** `Trekk/AppIcon.icon` holds every iPhone home-screen style; change it in Icon Composer. The same shape is `TrekkMark` (WelcomeView.swift) and, on Android, `ic_trekk` (launcher, themed icon, lock screen, welcome page) and `ic_notify` (notifications). `LogoDots.isLogo` (both apps) draws it with dashes. Change them all together. It is black or white, never orange. iOS keeps showing an app's old blank icon in notifications after an update adds the first icon, until the phone restarts (reproduced on the simulator on 25 December 2026). Nothing in the app can change that.
- **Nothing is built while the Android deck moves (0.9.12).** The user found it stuck and heavy. Causes that were measured: the debug build, visible cards rebuilt at every page change, new cards built in the middle of a swipe, and a spring that stopped 1% (10 pixels) early and jumped the rest. Now every card is built beforehand, one per frame after Home opens (`built`), the position is read only while drawing, and nothing that changes with the page is passed to `AccountCard`. Keep `visibilityThreshold` on the spring. A far dot goes through all the cards in between. The iPhone does the same since build 89: `AccountCardStack` keeps every card built, because building one in the middle of the movement took longer than a frame.
- **Card pager (build 84, Android 0.9.10).** Bare dots with no capsule, because the user found the old one too big: the active dot is a short bar in the text colour, and a small plus at the end is the Manage cards page. Tap or scrub to choose a card. The touch area is taller than the room the dots take, and a touch goes to the nearest dot (`PagerMath`, Kotlin `pageAt`).
- **The deck ends (build 84, Android 0.9.10).** It doesn't loop: only cards that really come next peek out, and nothing sits behind Manage cards. Tap the exposed right edge to advance. On iPhone, keep the plain `VStack` around `AccountCardDeck`: as the list row's own root view the deck drew only a third of the frames while dragged, and no test noticed. The user likes the cards' animation and size, so don't change them, not even to fill the empty edge beside the last card.
- **The name on Home (build 92, Android 0.9.16).** `DisplayName` (Domain, ported to Kotlin): the username, then the Google login's name, then one made from the email (this order since build 93), else "Home". The login's name is kept with the session, not in a record. The user found the old heading size too big, so it is title 2, on one line.
- **No entry buttons on Home (build 84, Android 0.9.10).** The user removed Expense, Income and Transfer from above the cards because they pushed the page down. The + in the tab bar adds all three.
- **The total is only on the last page (build 83).** The user removed the All Accounts card in build 76, then asked for this layout: accounts first, and Available funds on Manage cards at the end. It leaves out PayLater, credit cards and accounts not counted in net worth. Don't add another total to Home. The accounts' order is the user's: More → Accounts, hold and drag. It is stored in `AccountExtra.order` and syncs; use `[Account].inOrder` (Kotlin `book.accounts`) for anything the user sees. Automatic logging still picks an account the old way, so rearranging never changes where a payment goes.
- **Chart labels** are placed with `ChartProxy` at the middle of a bar or point (Home trend, Reports). An `AxisValueLabel` starts at its date instead of being centred on it.
- **Form fields:** every money input uses `MoneyField` (Theme.swift): "RM" prefix, two-decimal typing guard, clear (×) button; `allowsNegative` for opening balances and balance targets. Every plain text input in a form uses `ClearableTextField`. Every other number field uses `.numbersOnly(_:whole:)`: a number keyboard alone doesn't stop a paste or a full keyboard (Kotlin `Money.limitDecimals`, `Money.wholeNumber`). Do not use a bare `TextField` in a form. The add-to-goal prompt is an iOS alert and is the one exception.
- **Subscriptions and Bills.** Goals and More → Recurring show subscription settings and monthly equivalent costs. Home has one Bills & Debt card (what is left this month, and the debt with its next bill). Show in Bills enables the checklist for a subscription. Automatically logs a dated expense when Trekk is active on or after the due date. When I tick it records a confirmed expense from the checklist. Reminder only tracks payment without writing to Transactions. Modes that record expenses require a paying account before logging.
- **Subscription form actions.** Add Subscription, or Save changes and Delete Subscription when editing, sit below Category inside the scrollable form. Delete Subscription stays centered and uses a confirmation dialog.
- **Budget cards (build 126, Android 0.12.6).** After a picture the user sent: `BudgetCard` with `BudgetRing`, two in a row, the overall budget as wide as the page, one column at the accessibility text sizes. Icon and ring have the category's colour with a soft glow in Dark only. `BudgetStatus.left` and `pace` (Domain, ported to Kotlin) are the two small lines, `note` is what screen readers say. On iPhone they are one list row, so there is no context menu (a list makes one for the whole row, and Delete could mean any tile) and the title is part of the row. Savings goals kept their card, because the user asked for budgets.
- **Savings goals:** a goal card has a `+ Add` button that adds to `savedSen` through `Repository.addToGoal`; tapping the card edits it.
- **Transactions search:** a custom glass search bar (placeholder "Search") as wide as the page. No `.searchable`. Calendar and Sort stay in the toolbar.
- **One Bills & Debt page (build 80, Android 0.9.7).** The user didn't want two similar cards. Home has one card and More one row; both open `BillsAndDebtView` (Kotlin `BillsPage`), with a Bills / Debt switch at the top. Bills opens first. The chosen month stays while looking at Debt. Don't add a second entry for either half.
- **Loans are listed once (build 81, Android 0.9.8).** `LoansCard` sits in Debt and replaced the PayLater accounts and Purchases lists there and the card in Goals. It shows every provider, those with nothing owed last. Fully paid and cancelled plans are under Finished plans. Provider settings open from the plan page, because a provider with one plan opens that plan. Goals holds subscriptions, budgets and savings only.
- **Back swipe on Android (0.9.6).** A page follows the finger and slides off in one piece; a form slides down. The page below is dimmed until it is back in place. `Screen.open` is the only number that places both pages, so don't shrink or round the page as well: that left strips of the page below around it.
- **Trend chart on Android (0.9.5).** Changing W / M / Y moves the line, gridlines and labels from their old places to the new ones, as Swift Charts does. Each range has a share of the screen (`shares`, always adding up to 1) on the `.snappy` spring, so a tap in the middle of a change carries on. Week and month share a height on the way; the year keeps its own, because a month's total is far taller than a day's.
- **Trend chart scrubbing (build 83, Android 0.9.9).** The line and its dot follow the finger along the drawn curve, never from day to day. The text beside it names the nearest day or month, because nothing was spent between two. The line stops at today. The text keeps its place beside the line (`TrendGeometry.follow`) and springs only when the curve or the edge is in the way. A moving finger redraws the line alone: on iPhone only `TrendScrubLine` observes `TrendScrub`, on Android the chart is kept by `drawWithCache`. Don't read the finger's position in HomeView's body. Marks, gridlines and labels use the bucket midpoint (`center(_:)` in HomeView), and labels sit below the plot.
- **The iPhone's trend line glides (build 86).** The user found it jagged next to Android's. Causes that were measured: the chart's binding read the observed finger position in HomeView's body, so every touch rebuilt Home and the chart (keep `TrendScrub.date` unobserved); views move only in whole pixels (line and dot are one `Canvas`, the text moves by a transform); touches arrive at uneven moments and tremble (`TrendFollow` evens them out, about 25 ms behind the finger, resting exactly on it); and `.animation(_:body:)` never animated the text. A display link that asks for 120 Hz draws the frames and stops when all is at rest. With Reduce Motion the line goes straight to the finger. The Android version is the one the user likes: leave it.
- **120 frames a second.** `Trekk-Info.plist` holds the one key Xcode can't generate, `CADisableMinimumFrameDurationOnPhone`. Without it iOS keeps animations at 60.
- **Categories (build 119, Android 0.11.7).** `CategoryRules.starters` (both apps) holds the default categories and their subcategories in the order they are offered; `inOrder` (Kotlin `ordered`) puts the user's own after them, then Income, then Other, and Income first for money in. `addLaterStarters` gives existing data the newer ones once (`trekk.didAddLaterStarters`, Kotlin meta `starters.later`), with ids from the name so that two phones add one set. It never brings back an old default the user deleted, and does nothing when another phone has already done it.
- **Choosing a category (build 119).** `CategoryPicker` (CategoryPicker.swift, CategoryScreens.kt) is the only way in a form: a row that opens a page of coloured icons with a search. The user found the plain dropdown too long. Don't use a menu for categories again.
- **Category colours (build 119).** 0xE8742E is stored when nobody chose a colour, and then the colour follows the name, as "tag" does for icons. Always draw `displayColor` (Kotlin `color`), never `colorHex`.
- **Words before the model (build 119).** A hair studio landed in Entertainment because no word covered it and the model guessed. A word that clearly says what is sold belongs in `merchantRules`, the same in both apps and in one category only. Don't add words that are also places or parts of other phrases: "auto" (auto debit), "pasar" (Pasar Seni), "church" (Church Street), "gunting" (ayam gunting).
- **Category icons:** always draw a category through `Category.displaySymbol`, never `symbolName` directly. `CategoryRules` maps known subscription merchants (OpenAI/ChatGPT etc.) and common Malaysian chains to the default categories by whole-word match when a notification or Apple Pay expense is logged or a merchant is typed in the form. Keywords are written normalised ("7 eleven", "mcdonald s"); the longest matching keyword wins ("uber eats" → Food beats "uber" → Transport). Travel and Education rules only apply when the user has such a category, else Other.
- **Spending by Category card (Transactions):** It shows the same payments as the list. The spending card has `.geometryGroup()`, so it moves in one piece when the chips above it come and go. The spending card lists the top 4 categories by spend plus "Other" (`Ledger.visibleCategoryCount`; ranking follows spend in the selected period), with no expand/collapse row and no In/Out/Net footer. The ring only animates a touch, never other figures (`.transaction { $0.animation = nil }`). Do not add height-reveal frames, `onGeometryChange` feedback, `.compositingGroup()`, or an extracted `Equatable` donut: Codex's builds 12 to 16 did, and the screen felt heavy and janky. Do not add an In/Out/Net footer or "X more" dropdown unless the user asks. The line under the period (count, income, transfers) appears only when something besides the dates is on, and stays inside the card.
- **Transactions filters (build 91, Android 0.9.15).** One `TransactionFilter` (Domain, ported to Kotlin) holds the search, filters, dates and order, and its `apply` feeds the list, ring, line and calendar, so they can't disagree. Never filter in a view. Several choices of one kind mean "or", different kinds mean "and". A transfer is one row. "No category" leaves out transfers and balance corrections. The JSON keys are the same in both apps, old filters with `type`, `categoryID` and `accountID` are still read, and a value this version doesn't know is skipped. Tapping a legend row filters by it. Payment method, Need or Want and source were left out on purpose, to keep the page short.
- **More menu (build 90, Android 0.9.14).** Related settings share one card with a small grey title and lines that start at the text, as the user asked: Preferences, Money, Logging, Planning, People, Insights, Backup & Import. The user removed the Privacy & Data page (build 102). Add a new page to one of these groups. No navigation chevrons. On iPhone it is a `ScrollView`, not a `List`, because several links in one List row can open the wrong page.
- **Under the status bar (build 90, Android 0.9.14).** What scrolls away there blurs and fades. iPhone: `.scrollEdgeEffectStyle(.soft, for: .top)` in the three page backgrounds of Theme.swift. Android: `Modifier.softTop` on the lists of the main tabs, which run under the status bar; Transactions fades below its title. The blur lies whole under the fading list, or the page shines through as a pale band. It is weaker in Light, because the account cards are black there and so is the clock. Android 11 and older only fade.
- **Transactions header date:** a transparent, non-sticky date label sits beside the header menu and changes at date-group boundaries (no per-frame geometry dictionaries). Day headers inside the list are plain text with no black bar.
- **Section headers** use `cardAlignedHeader()` so they line up with the 20pt card inset.
- **Tab bar** shows icons only; each tab keeps its name as the accessibility label.
- **Category reassignment:** Swipe left and tap Delete. Linked categories open a From/To sheet with a destination menu and a separate confirmation. The repository moves linked transactions, recurring items, subscriptions and a lone category budget in one save. If both categories have budgets, choose another destination or resolve the limits in Goals.
- **Trend chart:** Home opens on the current Monday–Sunday week in Kuala Lumpur time. `Ledger.spendingTrend(for:range:containing:)` returns net spending per bucket (day for week/month, month for year), zero-filled up to today. The chart and card clip their contents during range changes. The weekly x domain runs from the Monday midpoint to the Sunday midpoint with 16pt of horizontal scale padding on each side. Month and year use their full calendar periods and 8pt of horizontal scale padding. Visual check on the phone pending.

## PayLater (Bills & Debt) decisions

- **Ledger (build 65, paid-as-spent).** A PayLater account is a Trekk `Account` with provider `.paylater` plus a `PayLaterAccountModel` with the same id. Adding a plan writes no transaction except a down payment (an expense from the paying account on the purchase date). Every repayment is an expense from the paying account in the plan's category with `payLaterPurchaseID` (`recordPayLaterPayment`; a bill-level payment is split per plan, oldest instalment first), so spending counts once, when paid. Adjustments only change the schedule. `PayLaterLedger.payments(from:purchases:accountIDs:)` reads those expenses plus legacy transfers. `migratePayLaterToPaidAsSpent` (RootView startup, once) converts data from builds 60–64. PayLater card balances on Home come from the ledger, not `Ledger.balanceSen`.
- **Single source of truth.** `PayLaterLedger` (Domain/PayLater.swift) applies payments to each account's oldest unpaid instalment first. No allocation is stored, so editing or deleting a payment or purchase always recomputes bills. Bills group instalments per account per KL month.
- **Schedules.** `schedule` is the agreed plan; adjustments are applied on top by `PayLaterMath.apply` and never written into it. Editing keeps instalments already due (`PayLaterMath.rebuild`). Splits are integer sen; the last instalment carries the leftover sen.
- **Rules.** `PayLaterRule` holds versioned defaults with source URL and date (SPayLater 1.5%/month, 1 month free; TikTok 1.5% per month of tenure + 8% SST on the fee, unverified against real checkouts). Estimate purchases copy the rate they used. Checkout or statement figures always override estimates.
- **Guards.** Purchase expenses, down payments and adjustment transactions can only change through Bills & Debt (`RepositoryError.linkedToPayLater`). An account with PayLater purchases can't be deleted. An identical payment within 2 minutes is rejected (`duplicatePayment`).
- **Possible late charges** are warnings only until the user taps Charged, which adds a one-instalment charge to that bill.
- **Forecast and affordability** use bank, cash and e-wallet balances only (never PayLater or credit limits), recurring income and expenses, subscriptions, unpaid instalments and the user's essential spending and buffer (`trekk.cashBufferSen`, `trekk.essentialMonthlySen`). With no income set up, a dip below the buffer is "insufficient information".
- **AI** is optional (`trekk.aiExplanations`), on-device `SystemLanguageModel` only, never Private Cloud Compute. It only rewords the figures from `SpendingInsights` / `AffordabilityResult`.
- **AI categories (build 66).** `AICategorizer` (Features) runs after each Shortcuts log (3 rows, inside the intent, after the save) and when Trekk becomes active (30 rows). It only touches confirmed notification/Wallet expenses with no category or the automatic Other that were never edited (`updatedAt == createdAt`, `Repository.loggedExpensesNeedingCategory`). It tries history and `CategoryRules` first, skips names of people (BIN/BINTI/A/L/A/P, or starting with a common Chinese surname or Malay first name; build 67), then asks the on-device model for the kind of name (well-known brand, says what it sells, or unclear), the word that gives it away and a category or Unknown (`DynamicGenerationSchema`). Since build 119 it gets each category with its subcategories, never Income or Other, and `CategoryRules.isClue` refuses a word that isn't in the name or says nothing. Android does the same. Neither model can run on the Mac or the emulator, so the answers themselves aren't measured. Unclear and Unknown stay in Other: a wrong category is worse than Other. Picks are marked Auto and never teach merchant history. Rows the model answered are remembered in `trekk.aiCategoryTried2` (a new number asks them all again); a rate limit or timeout stops the run to retry later. The model sees only the merchant name and the names of categories and subcategories. No settings toggle.
- **Short names (build 67).** `addTransaction(automaticallyCategorize: true)` picks the category from the full merchant name, then saves `CategoryRules.shortName`. Typed names and rows logged before build 67 are not changed. `merchantKey` uses the short name, so history saved under a long name or another branch still matches. Everyday words (Apple, Shell, Giant) are not in the `brands` list.
- **Plans (build 61).** Loans & BNPL groups plans by provider (PayLater account); one-plan providers show the plan itself. Payments can target a plan/instalment (`Transaction.payLaterPurchaseID` / `payLaterInstalment`); targeted payments fill that instalment, then the plan, then the account's oldest. `paidBeforeCount` and reminder-only ticks (`reminderPaidNumbers`) count as paid with no transaction (`PayLaterLine.paidOutside`). Plans with Track monthly in Bills appear in BillsView; automatic plans are paid by `generateDuePayLaterPayments` (RootView, on active) from the creation day on, once (`autoProcessedThrough`). Settle in full = optional fee-correction adjustment to the quote + one targeted payment. Atome, Grab and Lazada have no rule: never add rates without a source.
- **Add sheet (build 63).** `PayLaterPurchaseForm` (LoanPlanForm.swift) is the "Loans & BNPL" sheet: Instalment plan or Running balance. Providers are `PayLaterProvider` chips; `Repository.payLaterAccountID(for:firstDue:)` finds or creates that provider's instalment account. Running balances are PayLater accounts with `isRunningBalance`; each monthly bill is a one-instalment purchase from `addStatement` (never automatic). Compare rates only ranks providers with a sourced `PayLaterRule`. Provider badges are neutral initials, never brand logos.
- **Form drafts (build 64).** iOS re-creates the Loans & BNPL sheet when the app returns, so `PayLaterPurchaseForm` mirrors its fields into `LoanFormDraft` (UserDefaults `trekk.loanFormDraft.new` or `.<plan id>`) and restores it in `init`. Add, Save and Cancel clear it; an untouched new form stores nothing. UI tests that open the sheet need a clean simulator or a Cancel at the end.
- **Navigation.** Bills & Debt rows are Buttons that set `navigationDestination(item:)`. Several NavigationLinks in one List row pushed the wrong bill.

## Rules

- **Follow `FABLE_SKILL.md` for every prompt** (bug fixes, feature improvements, anything else). Read it before starting and work through its stages: understand, plan, split, execute, verify, report. This project's Git workflow rules decide where tests run and how the work ships.
- `FABLE_SKILL.md` is the fable-playbook skill. Do not edit, reformat or move it unless the user asks.
- Money is integer sen (`Int`). Never `Float` or `Double`, including when parsing or formatting input.
- `Domain/` is plain Swift: no `import SwiftUI` or `import SwiftData`. Check: `grep -rnE "import (SwiftUI|SwiftData)" Trekk/Domain` must print nothing.
- All writes go through the repository. References between records are UUIDs; the repository enforces integrity.
- Months and day groups use the Asia/Kuala_Lumpur time zone, not the device zone.
- Only `confirmed` transactions count in totals. Transfers are neither spending nor income.
- Never invent bank or e-wallet notification formats. Parser formats come only from real anonymised samples.
- Raw notification text may be stored in review items for parser development. It must not appear in logs, exports (except the AI review log), or error messages outside the review inbox.
- Never commit or log real financial data, amounts, merchants or secrets. Test data is synthetic and labelled so.
- Check unfamiliar APIs against the installed SDK or Apple docs. If unsure, say so.
- **User freedom:** the user decides what they record. Do not add required fields, date limits, amount caps beyond data integrity, or other restrictions on what they can log unless they ask for one. Prefer optional fields. (Integrity checks such as valid amounts, existing accounts and not mixing up records stay.)
- Never weaken or delete tests to make them pass.
- Never claim something works unless it was run. Give the user a manual checklist for what can't be run.
- Commit and push as Git workflow says.

## Commands

Project: `Trekk.xcodeproj` (repo root), scheme `Trekk`, app target `Trekk`, test target `TrekkTests`. Xcode 27 project format is plain JSON (`project.xcproj`); sources are folder-synced, so new `.swift` files under `Trekk/` and `TrekkTests/` join the build automatically.

Simulator: "Trekk UITest" (iOS 27.2), id `DA0BD216-4B36-4824-AD89-B9260379C1D2`. The older "Trekk iPhone" simulator (`D3C076D7…`) no longer exists. Unit tests use in-memory stores, so they can run here too.

```
xcodebuild build -project Trekk.xcodeproj -scheme Trekk -destination 'platform=iOS Simulator,id=DA0BD216-4B36-4824-AD89-B9260379C1D2'
xcodebuild test  -project Trekk.xcodeproj -scheme Trekk -destination 'platform=iOS Simulator,id=DA0BD216-4B36-4824-AD89-B9260379C1D2' -only-testing:TrekkTests
```

Run one suite: add `-only-testing:TrekkTests/<SuiteName>`. See "Git workflow" for when to run them.

Build settings: iOS only, minimum 27.0, Swift language mode 6, default actor isolation `nonisolated` (so Domain is plain Swift; mark Data repository `@MainActor`; SwiftUI views are main-actor via `View`). Signing untouched (automatic, placeholder bundle ID `com.amiryzat.trekk`).

Physical device: "Amvx" (iPhone 17), UDID `00008150-00021CC836F3C01C`.
```
xcodebuild build -project Trekk.xcodeproj -scheme Trekk -destination 'platform=iOS,id=00008150-00021CC836F3C01C'
xcrun devicectl device install app --device 00008150-00021CC836F3C01C <path-to-.app>
```

Both at once, by cable or over Wi-Fi: `./install-iphone.sh`. It installs a Release build (since build 86), because unoptimised Swift is slow enough to show under a finger. Signing is the same as in Debug. The phone must be unlocked and on the same Wi-Fi. The home router drops the announcement Xcode finds the phone by, so `devicectl` says "unavailable" without a cable; the script asks the phone for that announcement directly and repeats it on the Mac while it installs.

## Layout

```
Trekk/
  App/TrekkApp.swift              — entry point, requests notification permission
  Data/
    Persistence.swift             — SwiftData models for accounts, categories, transactions, budgets, goals, recurring items and subscriptions
    Spaces.swift                  — one store and settings per person on the phone, and which one is open
    Repository.swift              — single write layer: CRUD, budgets, goals, recurring generation, bill ticks, review items, balance, validation
    SyncModels.swift              — the cloud field list of every stored record, the upload queue model, JSON and time formats
    SyncRepository.swift          — queueing, linking an account, applying cloud rows, merging duplicates (Repository extension)
    CloudClient.swift             — Supabase login (PKCE), token refresh, table requests, Keychain
    PeopleRepository.swift        — debts and bill splits (Repository extension)
    PayLaterRepository.swift      — PayLater accounts, purchases, adjustments, late charges and payments (Repository extension)
  Domain/                         — plain Swift only (no SwiftUI/SwiftData imports)
    Models.swift                  — value types: Account, Category, Transaction, TransactionDraft, enums (TransactionType, Provider, TransactionSource, TransactionStatus, PaymentMethod)
    Money.swift                   — integer-sen parsing, formatting, validation
    Ledger.swift                  — grouping, filtering, spending calculations, trend buckets (`TrendRange`, `spendingTrend`), Asia/Kuala_Lumpur calendar (weeks start Monday)
    Validation.swift              — draft validation, name rules
    NotificationFilter.swift      — OTP detection, bare-amount (Wallet duplicate) filter
    NotificationParsing.swift     — provider detection, parser dispatch, RytBankParser, GXBankParser, TNGParser, MaybankParser, AEONParser, PaymentMethodDetector
    TransferMatching.swift        — conservative two-sided internal transfer matching
    OwnTransfers.swift            — pairs an alert Trekk can't read with the other bank's alert
    PastDetails.swift             — merchants and notes used before, offered in the transaction form
    AlertNoise.swift              — which alerts Trekk can't read are promotions or notices, and what the user taught it
    LogoDots.swift                — the moving dashes of the sign-in page and the logo they gather into
    DisplayName.swift             — what Home calls the user
    Username.swift                — which usernames are allowed, and a first suggestion
    EmailAddress.swift            — valid addresses and likely typos
    LoggedNews.swift              — which automatic payments the user hasn't been told about
    CrossPhone.swift              — one payment or transfer logged by two phones; ids that match on every phone
    DeclinedPayment.swift         — Wallet's "Declined" notification cancels the Apple Pay log of that tap
    FuelHold.swift                — Setel's final price replaces the amount the bank had on hold
    CardPaymentDuplicate.swift    — drops the second log of one Apple Pay purchase (Wallet trigger vs bank notification)
    PayLater.swift                — PayLater providers, versioned rules, instalment maths, adjustments, bills and payment allocation
    CashForecast.swift            — day-by-day cash forecast and the affordability verdict
    SpendingInsights.swift        — deterministic insights (rising categories, unusual purchases, bill clusters, recurring, low cash)
    CategoryRules.swift           — maps known subscription merchants to the Subscriptions default category
    Subscription.swift            — billing cycles, monthly equivalent and subscription values
    Bills.swift                   — monthly bill occurrences, paid totals and account coverage
    ReceiptParsing.swift          — receipt OCR text → draft suggestions (ambiguous totals stay empty)
    Extras.swift                  — the extra JSON fields of stored records, repeat cycles and `SyncedItem`
    RingMath.swift                — which part of a ring a finger is on, and a category's colour on white
    NumberRoll.swift              — how the digits of a number turn into the next one
    ChartDrawing.swift            — when each bar, line and dot of a chart appears while it draws itself
    PeriodBar.swift               — which dates the period panel shows and steps to, and the balance over time
    BudgetPlan, MoneyPlan, NetWorth, Reports, People, Trip, Reminder, Template, TransactionFilter,
    QuickEntry, StatementParsing, ItemPrices — one file per feature, each ported to Kotlin under the same name
    CardStyle.swift               — bank logos, card designs and icons, and what an account's card looks like
    WalletCSV.swift               — Wallet CSV parsing, import preview, duplicate keys, export
  Features/
    RootView.swift                — `AppView` (sign-in page or Home) and the tab bar: Home, Statistics, +, Goals, More
    HomeView.swift                — account cards with small dots, spending trend and the line that follows the finger (W/M/Y), Recent Activity card
    TransactionsView.swift        — one glass card per day, search, date filter, spending-by-category chart
    TransactionFormView.swift     — add/edit transaction form
    AccountsView.swift            — the accounts screen: cards or list, sorting, deleting
    CategoryPicker.swift          — the form row and page that choose a category, and the subcategory chips
    CategoriesView.swift          — category list and custom appearance forms
    BudgetsView.swift             — Goals tab: subscriptions, budget and savings-goal cards
    RecurringTransactionsView.swift — subscriptions and monthly expense and income templates
    SubscriptionsView.swift       — subscription list and settings
    BillsView.swift               — the Bills & Debt page with its switch; monthly checklist, coverage and payment actions
    PayLaterView.swift            — the Debt half of Bills & Debt, bill detail and purchase detail
    PayLaterForms.swift           — PayLater account, purchase, payment, adjustment and cash-forecast settings forms
    PayLaterReminders.swift       — local due-date reminders for unpaid PayLater bills
    RenewReminder.swift           — says a day ahead that the 7-day signing ends
    AffordabilityView.swift       — affordability simulator, spending insights screen and the optional on-device AI explainer
    LoanPlanForm.swift            — "Loans & BNPL" add/edit sheet, Compare rates, running-balance bill form, provider badges
    LoggedBar.swift               — the bar that says what was logged, and the page behind Review
    LoansView.swift               — the Loans & BNPL card in Debt, provider screen, Settle in full, repayment budget
    SyncEngine.swift              — when and in which order to sync, account switching, errors
    WelcomeView.swift             — the sign-in page with sign-up and password reset, its moving logo, and `TrekkMark` (the logo's shape)
    CodeField.swift               — the code page, its six animated boxes and the Resend line
    PasswordField.swift           — the one password field, with the eye
    AccountSecurityView.swift     — the part of Profile about the login: username, email, password, ways to sign in, Sign Out, Delete Account
    ProfileView.swift             — the Profile page: picture, the login (AccountSection), and Sign In when it has expired
    CloudSyncView.swift           — More → Backup & Sync
    MoreView.swift                — Appearance, Backup & Sync, CSV, receipt scan, Review Inbox, accounts, categories, recurring and Smart Automation
    CSVTransferView.swift         — Wallet CSV import preview/confirm and export
    ReceiptScanView.swift         — camera scan / photo import, Vision OCR, opens the transaction form with suggestions
    AccountEditView.swift         — add or edit an account with the live card, opening balance and balance adjustment
    TrendGeometry.swift           — plain geometry for the trend scrub readout, and `TrendFollow`, which evens out the finger's movement
    AICategorizer.swift           — fills categories for logged expenses after saving: chain list, then the on-device model
    ReviewInboxView.swift         — review inbox: list needsReview items, view raw text, convert or dismiss, JSONL export
    CategoryRing.swift            — the ring of categories and its card
    RollingText.swift             — the text whose numbers roll (`NumberRoll`)
    AccountCard.swift             — the account card, the Manage cards page, the eye and the figures on a card
    AccountWallet.swift           — the wallet stack of the accounts screen and its movement
    Theme.swift                   — adaptive palettes, typography, app canvas, shared cards, rows and form inputs, `PressStyle`
    AppLockView, BudgetAlerts, TemplatesView, StatementImportView, ItemPricesView, MoneyPlanView, TripsView, RemindersView,
    PeopleView, BillSplitView, MonthlyReportView, NetWorthView, TransactionCalendarView — one file per screen
    PeriodPanel.swift             — the period panel, its movement, and the chips of what is on
    FilterOptions.swift           — the filters in the open panel
    StatisticsView.swift          — the Statistics tab, its cards and the pages behind them
    ReportsView.swift             — report parts shared by Statistics, Monthly Report and Net Worth, and the PDF
    UserMessage.swift             — error → user-facing message mapping
  Intents/
    LogTransactionIntent.swift    — LogTransactionIntent, LogApplePayIntent, TrekkNotification, TrekkShortcuts
  AppIcon.icon/                   — the app icon (Icon Composer): one shape, colours per home-screen style
  LogBankAlert.shortcut           — signed shortcut for notification trigger automation
  LogApplePay.shortcut            — signed shortcut for Wallet trigger automation
TrekkTests/
  RepositoryTests.swift           — CRUD, seeding (incl. one-time Subscriptions add), reassignment, review items, raw text, discard
  NotificationParsingTests.swift  — 35 tests: Ryt Bank, GXBank, TNG, parser dispatch, filters, payment methods, auto-logging handler
  NotificationFilterTests.swift   — 2 tests: OTP detection
  TransferMatchingTests.swift     — two-sided notification transfer matching and ambiguity rules
  PayLaterTests.swift             — PayLater maths, payment allocation, cash forecast, affordability and repository flows (synthetic)
  LedgerTests.swift               — grouping, filtering, spending calculations, trend bucketing
  MoneyTests.swift                — parsing, formatting edge cases
  ValidationTests.swift           — draft validation rules
  CardStyleTests, AccountCardTests — looks and their pictures, the split opening balance, the figures on a card, the wallet stack
  PagerMathTests.swift            — pager tap/scrub position to page index, and how the account cards settle and change
  PastDetailsTests.swift          — which past merchants and notes are offered, and in which order
  SmokeTests.swift                — basic sanity checks
  SyncTests.swift                 — two phones and an in-memory server: restore, merge, conflicts, deletions, double logging, account switching. Three more run only against the live project (TEST_RUNNER_TREKK_LIVE_*)
  OwnTransfersTests.swift         — transfers where one bank's alert can't be read, also across two phones
  SignOutTests.swift              — two people on one phone, and data from before there was an account, unsynced changes, a sync still running, copying guest data, alert text
  LoginTests.swift                — codes, reset, connecting accounts, email and password rules, tokens of the right person
  AlertNoiseTests.swift           — promotions, notices and payments told apart, and learning (made-up alerts)
  LogoDotsTests.swift             — the dashes form the logo, stay on the page and never jump
  LoggedNewsTests.swift           — which payments the bar counts
  DeclinedPaymentTests.swift      — declined taps in every alert order, and payments that must stay
  FuelHoldTests.swift             — Setel hold and final price in both orders, also across two phones
  RenewReminderTests.swift        — the date inside a signed profile, and when the reminder comes
  RingMathTests.swift             — which part a finger is on, and colours on white
  NumberRollTests.swift           — a number ends on its new value, also when interrupted, and turns the right way
  ChartDrawingTests.swift         — a chart starts empty, ends whole and never goes back
  PeriodBarTests.swift            — the panel's dates and steps, and the balance over time
  TransactionFilterTests.swift    — each filter, combined ones, totals, the ring, order and the saved format; Android has the same cases
  ProfileTests.swift              — profile sync, password rules, server messages, and usernames between two people
  ItemsTests, BudgetPlanTests, BillsAndRecurringTests, PaymentMatchTests, PeopleTests, QuickEntryTests, ReportsTests,
  StatementImportTests            — the features of build 76
  ThemeTests.swift                — every pair of colours measured in Dark and Light, also with Increase Contrast; `PaletteTest` is Android's
  BasicMVPTests, CategoryRulesTests, ReceiptParsingTests, TransactionRowTitleTests,
  TransactionScrollDateTests, TrendGeometryTests, WalletCSVTests — one suite per feature named in the file
TrekkUITests/
  CategoryPickerUITests.swift     — a category from the icons, a subcategory from the search, and None
  AddTransactionUITests.swift     — types into the transaction form
  BillsUITests.swift              — opens Bills from Home and checks payment and Undo across tabs
  AppearanceUITests.swift         — exercises both themes, sheets, and preference persistence across relaunch
  PeriodPanelUITests.swift        — periods and filters by swipe and pull on Transactions and Statistics, and the way there and back
  PayLaterUITests.swift           — Loans & BNPL flow (plan, Compare rates, running balance, payment, Bills) with screenshots in both appearances
  PlanningUITests.swift           — opens every page and add form of build 76, and drags an account to the top
  AccountCardsUITests.swift       — an account from its logo to its deletion, through the deck, the stack, the list and hidden balances
  WelcomeUITests.swift            — every sign-in page, the password field key by key, and a real account from sign-up to deletion (TEST_RUNNER_TREKK_LIVE_SIGNUP=1)
  TransactionFilterUITests.swift  — filters chosen together, taken off one by one, saved, dates, the ring's legend and the search
  TransactionDetailsUITests.swift — a removed merchant stays removed, past merchants and notes can be picked, the amount refuses letters
  CloudSyncUITests.swift          — an expired login opens the sign-in page from Backup & Sync and Profile, and goes back
  LoanFormDraftUITests.swift      — the Loans & BNPL sheet keeps typed values after leaving the app or a relaunch; Cancel clears them
```

UI tests start on Home with `-trekk.tests.home YES`, which only works in a simulator and acts like an expired login.

At build 119 the iPhone tests contained 379 tests. On build 119 all passed (3 only run with a throwaway login on the live project), and so did the UI tests of the period panel, filters, transaction details, Bills, account cards, planning and Appearance. On build 107 so did the UI tests of Appearance, Bills, account cards, Backup & Sync, planning, loans, form drafts and the sign-in pages, each on a fresh install. The Welcome test switches codes off for itself, because the live server would email a real one. Run the unit tests on a fresh install: some read the app's own settings, so a simulator that is logged in fails them. They can be split over two simulators from one `build-for-testing`. The Welcome test failed once while the Mac was overloaded, then passed three times, so run it with nothing else going. The notification question doesn't appear on a just-erased simulator, so delete the app rather than erase the simulator before the Welcome test.

## Which app is on which phone (the user, 23 December 2026)

| Phone | Apps the user uses there |
|---|---|
| iPhone (Amvx) | Ryt Bank, GXBank, Setel |
| Xiaomi 15T | Maybank, Bank Islam, AEON Bank, Touch 'n Go |

Each phone sees only its own apps' alerts, so a transfer between the two groups has one half on each phone and is paired after a sync. Setel can only be read through the iPhone's Shortcuts automation; there is nothing to link on Android.

## Open items (handoff)

- Verified build 120 on Amvx and Android 0.12.0 (version code 50) on Xiaomi 15T on 26 December 2026. See BILL_SPLITS.md for remaining real-receipt checks.

- Build 127: waiting for the user: whether the panel feels smooth on the iPhone at 120 Hz. Holding a payment was tried on Home; the same menu in Trips, Who Owes Who and PayLater payments was only built. Reduce Motion and VoiceOver weren't tried.
- Build 126, Android 0.12.6: waiting for the user: the budget cards on both phones. VoiceOver, TalkBack and very large text weren't tried.
- Build 125, Android 0.12.5: waiting for the user: the ring and the colours on both phones. The ring in Trips, Reduce Motion, VoiceOver and TalkBack weren't tried.
- Build 124, Android 0.12.4: waiting for the user: how the rolling numbers feel on both phones. Statistics, its Spending page, and search and filters in Transactions were looked at on simulators. Bills, Money Plan, Monthly Report, Net Worth, Reduce Motion, VoiceOver and TalkBack weren't.
- Build 119, Android 0.11.7: waiting for the user: the new categories, their colours and the page that chooses them on both phones, and how well the two on-device models sort shops no word covers. VoiceOver and TalkBack weren't tried.
- Build 118, Android 0.11.6: waiting for the user: the empty pages without explanations and buttons. Only built, at the user's request; `TransactionFilterUITests` was changed for it but not run.
- Build 117, Android 0.11.5: waiting for the user: Transactions without the tab bar and its rising panel on both phones. VoiceOver itself and Reduce Motion weren't tried.
- Build 116, Android 0.11.4: waiting for the user: how the panel slides at a change of tabs on both phones. Reduce Motion wasn't tried.
- Build 115, Android 0.11.3: waiting for the user: how the opening cards, the drawing charts and the Appearance switch feel on both phones, and the new header of Android's pages. VoiceOver, TalkBack and Reduce Motion weren't tried.
- Build 114, Android 0.11.2: waiting for the user: the tidied filters without the button on both phones. Looked at on simulators only; no tests were run, at the user's request. `TransactionFilterUITests` and `PeriodPanelTest` were changed for the new rows but not run.
- Build 113, Android 0.11.1: waiting for the user: the new colours on both phones, in Dark and Light. Known limits: iOS draws its own red Delete button, switches and disabled buttons; a form field is told apart by its label and fill, with a strong border only under Increase Contrast; on an account card with a very bright design (yellow) the small figures near the glowing corner are below 4.5. VoiceOver, TalkBack and Reduce Transparency weren't tried.
- Build 112, Android 0.11.0: waiting for the user: how the period panel feels on both phones, and whether Transactions opening on This month is right. VoiceOver and TalkBack weren't tried.
- Builds 110 and 111, Android 0.10.10 and 0.10.11: waiting for the user: the single Profile page and its two buttons on both phones. The new button order was only built, at the user's request. VoiceOver and TalkBack weren't tried.
- Build 109: Google's logo in Account & Security, looked at on the simulator.
- Build 108: a real Google account is connected on the iPhone (the user's screenshot, 26 December 2026). The refusal was reproduced on the simulator by pulling Notification Center over Trekk. What kept Trekk from the front on the real phone isn't known; the user's Mac had iPhone Mirroring open.
- Build 107, Android 0.10.9: waiting for the user: how the way from the login into Home feels on both phones. VoiceOver and TalkBack weren't tried.
- Build 106, Android 0.10.8: waiting for the user: choosing a new password with a real reset email on a phone.
- Build 105, Android 0.10.7: waiting for the user: Verify without the jump, now with a real code. Checked on the live server on 26 December 2026: a real email with a 6-digit code was sent, a wrong code was refused and the right one signed in; the test account was deleted. Not tried yet: the sign-up code page in the apps with a real email, and changing the email.
- Build 104, Android 0.10.6: waiting for the user: the new sign-in pages, mistakes under the fields and the code boxes on both phones. On the iPhone simulator a throwaway account signed up, typed a wrong and the right code, signed out and in, and was deleted, on the live server. The UI tests were changed for the new pages but not run, at the user's request.
- Build 102, Android 0.10.5: Waiting for the user: Verify on a phone with a real email.
- Builds 100 and 101, Android 0.10.3 and 0.10.4: the three sign-up pages, their bar and the links under the button were tested on simulators. Waiting for the user's opinion.
- Build 99, Android 0.10.2: text removed from the sign-in pages, only built. Waiting for the user's opinion. A reset for an unconfirmed email never arrives; since build 106 the page says so.
- Build 98, Android 0.10.1: waiting for the user: signing up with an email on both phones, and whether the pages are simple enough now. The server clears a typed email once it is confirmed; that step wasn't tried on the live server. The UI tests of Bills, Loans, cards, filters and planning got the new start flag but weren't run.
- Build 97, Android 0.10.0: waiting for the user: a real Google login, switching accounts on both phones. Connecting and disconnecting Google was never tried for real. `SyncLiveTest` passed against the live server on 26 December 2026.
- Build 93, Android 0.9.17: usernames. Waiting for the user: the page that asks for a name after a real Google login (their own name was reserved already), and logging in with the username.
- Build 92, Android 0.9.16: the name on Home was only built and installed. Waiting for the user: whether the right name shows, and its size.
- Build 91, Android 0.9.15: the Transactions filters were tested on simulators on 25 December 2026. Waiting for the user: whether the filter page and chips feel right, and whether a filter is missing. VoiceOver and TalkBack weren't tried.
- Build 90, Android 0.9.14: the date filter's movement, the grouped More page and the blur under the status bar were tested on simulators on 25 December 2026. Waiting for the user's opinion on both phones.
- Build 89, Android 0.9.13: the bar, the alert filter, the iPhone's dots and the list's amounts were tested on simulators on 25 December 2026. Waiting for the user: how the dots feel on the iPhone at 120 Hz, whether the bar is useful, and whether a real payment ever lands in Filtered alerts. On the iPhone's bar, VoiceOver, Reduce Motion and a payment that arrives by sync weren't tried.
- Android 0.9.12: the deck was measured and recorded on the emulator at 60 Hz on 25 December 2026. Waiting for the user: how it feels on the Xiaomi.
- Builds 87 and 88: waiting for the user: whether the logo shows in notifications after restarting the iPhone, and whether the renew reminder arrives. The Mac's automatic renewal should first run by itself around 29 December 2026: check the log.
- Build 86: the trend line's movement was measured on the simulator at 60 Hz on 25 December 2026. Waiting for the user: whether it now feels like Android's on the iPhone at 120 Hz, and the vibration.
- Build 84, Android 0.9.10: the small dots, the deck's end and the removed buttons were tested and recorded on simulators on 25 December 2026. Waiting for the user's opinion on both phones.
- Build 83, Android 0.9.9: the account cards, the accounts screen, the editor and the trend line that follows the finger were tested and recorded on simulators on 25 December 2026. Waiting for the user: how they feel on both phones, and whether the logos are the right ones. Tabung Haji's picture is its app's THiJARI logo, because its website couldn't be reached. On iPhone the page doesn't scroll while a card is dragged, so with many accounts a long move takes two drags. VoiceOver and TalkBack weren't tried.
- Builds 80 and 81, Android 0.9.7 and 0.9.8: the single Bills & Debt page and the loans moved into it were tested on simulators on 25 December 2026. Waiting for the user's opinion.
- Build 82: the account cards on the iPhone move like Android's. Recorded and measured on the simulator on 25 December 2026. Waiting for the user's opinion on the phone.
- Android 0.9.5 and 0.9.6: the trend chart's movement and the back swipe were recorded on the emulator only. How they feel on the Xiaomi is for the user to say.
- Build 79 and Android 0.9.4: tested on simulators on 24 December 2026. Waiting for the user: row titles without a merchant, the merchant and note suggestions, and number fields refusing letters, on both phones.
- Builds 77 and 78, Android 0.9.2 and 0.9.3: tested on simulators and installed on both phones on 24 December 2026. Waiting for the user: how the cards and the press effect feel, the vibration when a bill is paid, the icon in Dark, Clear and Tinted on the iPhone, and the themed icon on the Xiaomi.
- The opening balances of the Ryt, GXBank, Touch 'n Go, Maybank and AEON accounts were set again on 24 December 2026 at the user's request, in the cloud (see `supabase/README.md`). Ryt had an amount on hold then, so it can be slightly off once the final charge is known.
- Build 75: whether the notification automation passes Wallet's and Setel's alerts to Trekk as expected is unconfirmed on the phone. The user has to add both apps to it. How Ryt reports the final fuel charge afterwards, if it does, is unknown.

- Builds 70 and 71 and Android 0.4: the user authorised pushing without a phone check. Ryt (iPhone) → Maybank (Xiaomi) paired for real on 23 December 2026, and so did Maybank ↔ Touch 'n Go and Touch 'n Go → AEON Bank on the Xiaomi after 0.5. AEON Bank → Ryt across the two phones didn't pair until build 74 and Android 0.7. Remaining: Bank Islam, which needs real anonymised alerts.
- iPhone build 69 and Android 0.2 with Backup & Sync are shipped (user confirmed by asking to push). Google login was switched on afterwards (23 December 2026) and worked on Amvx with its first sync. Both phones have since synced to the same counts.
- Android 0.1 and iPhone build 68 (OTP filter fix) are on `main`, merged at the user's request before a real-phone check.
- Android needs real, anonymised alerts from each bank's Android app. The parsers use the iPhone wording.
- Build 67 is shipped (user confirmed): short shop names and no category guesses for names of people. The stricter model prompt has not been measured (the model was not ready on the Mac).
- Build 66 is shipped (user confirmed): bigger shop list and the background on-device category fallback. Whether the model runs inside a Shortcuts-launched intent while the phone is locked is unconfirmed; rows it misses are categorised when Trekk opens.
- Build 65 is shipped (user confirmed). Loans & BNPL follows the competitor's BNPL screenshots in `References/Belanje/` (git-ignored, outside the app target). Don't copy their logos or exact styling; use Trekk's theme.
- Loans & BNPL gaps: the reference's snowflake icon isn't implemented (meaning unknown); PayLater due-date reminders still need a real phone check.
- Not tried yet (build 76, Android 0.9): Statement Import with real bank files (iPhone and Android) and a password-protected PDF, sharing a report, the Android widget on a real home screen, reminders after a restart, App Lock during a Google login.
- UI tests that open the Loans & BNPL sheet leave a draft unless they tap Cancel; erase the "Trekk UITest" simulator before a full run.

- Receipt OCR: More → Scan Receipt supports a single-page camera scan or photo import. Vision OCR runs off the main actor; extracted merchant/date/total are suggestions in the existing form. Saving requires user confirmation and a paying account. Images and OCR text are not persisted. Test coverage is synthetic (it ran and passed on build 65). Real BM/faded receipt accuracy sampling is still required; Foundation Models extraction remains unimplemented.

- Still unchecked on the phone (no confirmation recorded; all are in build 65): card separation, the My Cards gap, compact Recent Activity rows, solid secondary backgrounds and Bills labels in both appearances (builds 55–59); Bills payment, undo and existing-store migration (46); editing a subscription opens with its saved amount (47); the scrolling subscription form actions (53); the Apple Pay + bank alert logged once (20); merchant category learning (27).
- Idea under discussion, not started: on-device AI fallback (`FoundationModels`) for notifications the regex parsers return `.unrecognised` for. Create review items marked "AI-read" for the user to confirm, never auto-confirmed. Check first that the model can run inside the Shortcuts-launched intent (time limit) and how well it reads Malaysian bank text. No cloud models. Only optional Supabase sync may transmit financial data.
- Transfer pairing cannot tell apart back-to-back identical transfers if notifications arrive late (see "Key design patterns").
- Maybank: only "Funds Received" and "Scan & Pay" have real samples. Card payments, bills and transfers out still go to Review.
- The in-app Shortcuts setup depends on the user's automation including the apps used on the iPhone (Ryt, GXBank, Setel, and Wallet for declined payments); if auto-log silently stops, check Shortcuts → Automation first.

## Key design patterns

- **Transaction model**: optional fields allow incomplete review items. Confirmed transactions require type + amount + date + account. Review items can have nil type, amount, etc.
- **Provider parsers**: each bank has its own `parse(_ text:) -> NotificationParseResult` returning `.parsed(...)`, `.skip`, or `.unrecognised`. Parsers are independent and tested individually.
- **Notification flow**: OTP filter → bare-amount filter → provider resolution → parser → confirmed transaction or review item.
- **Transfer pairing**: notification bank-transfer legs with the same amount on two owned accounts within 10 minutes become one transfer; ambiguous matches go to review. Known limit: back-to-back transfers of the same amount to the same person can pair with the wrong leg if a notification arrives late (Shortcuts can delay runs by 1-2 minutes). A leg only pairs if the other app's automation also fires, so each bank must be in the iPhone's notification automation or linked on the Android phone, whichever phone has it.
- **Declined Apple Pay taps (build 75).** The Shortcuts Wallet trigger also runs for a declined tap and has no status field (only Card or Pass, Merchant, Amount; checked in iOS 27.2). Wallet's own notification says "Declined • RM 3.00", so Wallet must be in the notification automation. Each of those cancels one Apple Pay log of that amount within 5 minutes, the earliest first, whichever arrives first (`DeclinedPayment`). A tap the bank's card alert confirmed gets payment method Card and is never cancelled. The wording is English only. iPhone only.
- **Review item flow**: unrecognised notification → `AlertNoise` → `addReviewItem(rawText:)` → Review Inbox UI → user converts to transaction (edit form) or dismisses (status → `.discarded`).
- **Subscription payment rollback.** Undo and transaction deletion use the same repository path. The linked billing date reopens in the same save, and later paid cycles and the regular billing cadence stay intact. Reopened automatic cycles wait for a manual tick. Reminder-only completions are stored on the subscription. Overall money in counts confirmed income and refunds. Account coverage also counts transfers into each account.
- **Balance**: `startingBalanceSen + income + refunds − expenses − outgoing transfers + incoming transfers`. Change Opening Balance and Adjust Balance With Record both set the balance exactly to the entered amount: they store it as `startingBalanceSen` and set `balanceBaselineAt`; only transactions recorded (`createdAt`) at or after that moment count, whatever their date. Older transactions stay in history. The adjustment's audit record is not applied again.

## Phase 1 decisions (approved defaults)

- Transactions are hard-deleted, except rows holding raw notification text: `deleteTransaction` marks those `.discarded` so the text is never erased (kept as parser and training data). `discarded` is also used for dismissed review items.
- The review list lives only in More → Review Inbox (the Home bell opens it too); Home shows no "Needs Review" section.
- Refund type is supported; `linkedTransactionID` stays empty until Phase 3.
- Validation: amount > 0 and <= RM 10,000,000.00; names trimmed, non-empty, <= 60 chars, unique ignoring case; transfers need two different accounts; any past, present or future date is allowed (no date limit).
- Amount input: optional `RM` prefix, optional `,` thousands separators, `.` decimal, at most 2 decimals (reject, never round).
- Schema includes all PRD fields now; draft-only fields are optional in storage.
- Unit tests are Swift Testing (`TrekkTests`). One XCUITest (`TrekkUITests`, XCTest) types into the transaction form; it writes to the app's real store, so run it only on the dedicated simulator "Trekk UITest" (id `DA0BD216-4B36-4824-AD89-B9260379C1D2`) with `-only-testing:TrekkUITests`. Several UI tests assume a fresh store; erase that simulator first if earlier runs left data.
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
