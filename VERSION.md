# Version history

The app version lives in `Trekk.xcodeproj/project.xcproj`:
`MARKETING_VERSION` (the user-facing version) and `CURRENT_PROJECT_VERSION` (the build number).

**Rule:** when a change is merged to `main`, add an entry below. Bump `CURRENT_PROJECT_VERSION` for every build installed on a device. Bump `MARKETING_VERSION` only when the user asks for a new version.

## Current

- **Version:** 1.0 (build 255); Android 0.34.0
- **Phase:** Basic MVP, Loans & BNPL, planning, people and reports shipped; Phase 3 gaps (duplicates, refund linking) remain
- **Head:** see `git log -1`

## History

### 1.0 (build 255) and Android 0.34.0, Paybacks

- Paybacks takes the place of Who Owes Who and Bill Split in More, and has a card on Home under Bills & Debt. It shows one card for each person, with one balance from everything between them.
- New payback: I paid (for one or more people, all theirs, split equally or by amount), They paid, or a loan. People are remembered and offered as chips.
- Paid back fills in what is open. Part of it, or too much, works: what is too much is then owed the other way.
- A payment that is already in Transactions can be chosen instead of recording it again, or opened and given to a person. It keeps its bank details, moves the account once and stops counting as income or spending. Taken out of Paybacks, it counts again, in the category the user had chosen.
- New subcategories Repayment and Lent & Borrowed in Finance.
- A person can be renamed; a name already in use joins two people.
- Bill Splits open from Paybacks. Net worth shows Owed to you and You owe people.
- Bank payments are matched to people. Trekk links one by itself when the name was linked to that person before and the amount is exactly what is open, and says so with Undo. Otherwise it asks on Home. A payment the user had already recorded isn't counted twice.
- Ask for payment on a person's page: the amount, a message that can be edited, and the QR of the account to pay to.
- Both phones need this version: an older one doesn't know who a payment belongs to.
- Matching and Ask for payment were only built, not tested.

### 1.0 (build 254) and Android 0.33.0, each account has its own QR picture

- The background photo, its framing, the blur and the other choices of the shared bank QR were one for all accounts. Each account now has its own, synced between the phones.
- An account without a photo shows a plus on the Photo tile.
- The photo chosen before isn't shown any more and has to be added again where it is wanted. Layout, card design and the hidden account number carry over.

### Android 0.32.2, the keyboard stays while scrolling

- Bank QR closed the keyboard at the first drag, so the other fields couldn't be reached while typing. A page now keeps it, as Android's forms and the iPhone already do. A tap on empty space, Back and the keyboard's own keys still close it.
- Only searches close it on a drag: Transactions, the spending ranking and the template page.
- The iPhone is unchanged.

### 1.0 (build 253) and Android 0.32.1, smaller account card QR

- The QR tile on the back of a card is 136 points on iPhone and up to 136 dp on Android.

### 1.0 (build 252) and Android 0.32.0, one QR background on both phones

- The photo behind the shared QR, each layout's framing, the blur, the chosen background, Poster or Card and Show account number were kept on each phone. They are now two synced items, `qrLook` and `qrPhoto`; no server migration.
- The photo is stored as a JPEG of at most about 500 KB. A download fetches it again only when it changes.
- What each phone had is brought over once. The iPhone's wins.
- Checks: compiled only, at the user's request. The server accepts the new download filter (tried without a login). Syncing a photo between the phones was not run.

### Android 0.31.2, bold QR words, one ring, live blur

- The shared QR picture and its preview were drawn hairline: the Montserrat file is a variable font that is Thin by default, and Compose's settings for it did not take. Android's own font builder makes the three weights now.
- With the photo chosen, Automatic had a ring too: an id that names no design passed for it.
- The blur only caught up when the finger rested, because every movement cancelled the copy being made. Each copy is now finished and shown, then the newest amount is taken, from a copy of the photo shrunk once.
- The iPhone has none of the three and is unchanged.
- Checks: compiled only, at the user's request. None of it was looked at on a screen.

### 1.0 (build 251) and Android 0.31.1, the QR picture sends again

- iPhone: WhatsApp showed a black picture and Telegram didn't open. The picture itself was fine (read back from the phone); the app wrapped the file in a share type of its own (since build 249), which their share extensions couldn't open. The system's share sheet now gets the file itself.
- The picture is a JPG at quality 85 on both phones, about half the size of the PNG.
- Checks: no tests, at the user's request. Sending to WhatsApp and Telegram wasn't tried; the user checks it on the phone.

### 1.0 (build 250), Share on the QR no longer freezes

- The picture was drawn and compressed on the main thread at the tap, while the share sheet was opening. It is now made 0.6 s after what it shows has come to rest, compressed away from the main thread, and the share only hands over the file. Share is faint for that moment.
- Each made picture has a folder of its own in the temporary folder, so two accounts at one bank can't send each other's.
- Android already makes it away from the main thread and is unchanged.
- Checks: built only, at the user's request. On a Mac, compressing took most of the time; the fix wasn't tried on a phone.

### 1.0 (build 249) and Android 0.31.0, crop the QR photo, share to Telegram

- A new photo opens the crop page in the shape of the layout on screen. Poster and Card each keep their own framing; the other starts in the middle. The whole picture is stored, at most 2048 px, with the framing beside it, so it can be framed again without losing quality.
- Tapping Photo while it is chosen offers **Choose Another** and **Adjust**.
- iPhone: sharing to Telegram sends the picture. The share handed over raw bytes, which Telegram's share extension takes for an already decoded image; it is a PNG file now. Android was not changed for this.
- Checks: no app tests were run, at the user's request. On a Mac, the crop sums matched the old square ones for logos and profile pictures and stayed inside the picture for both new shapes, and a file share arrived as a file where the old one arrived as bytes. The crop page wasn't looked at, and nothing was sent to Telegram.

### 1.0 (build 248), the QR page answers again with a photo background

- With a tall photo, Poster and Card stopped responding while Card was chosen. The photo fills the short preview past its edges; that part is clipped from view but still took the touches over the switch. The picture and its thumbnail now take none.
- Android is unchanged: it doesn't have the problem.
- Checks: no app tests were run. On a Mac, a small copy of the layout with a tall picture didn't answer a click on the switch before the change, and did after it.

### 1.0 (build 247) and Android 0.30.0, blur for the QR photo

- A **Blur** slider under the backgrounds, while Photo is chosen. The amount is kept on that phone with the other looks.
- Photo is the first tile of the scrolling row. Beside it, the other designs slid under it.
- The name is shown in capitals on the card's other side and the shared picture. It is stored as typed.
- The Share QR button at the bottom is now a share icon at the top right of the page.
- Android makes the soft copy itself (a small picture, averaged three times), because its blur effect needs Android 12 and doesn't reach the exported picture.
- Checks: no app tests were run, at the user's request. The iPhone's picture with blur was drawn on a Mac. Android's wasn't looked at.

### 1.0 (build 246) and Android 0.29.0, grain, photo background and a smooth layout switch

- The green waves are gone. The shared QR picture has a fine grain over the chosen design and its corner glow.
- **Photo** beside the backgrounds puts a picture from the gallery behind the QR, filling it, darkened by 45% so white words stay readable. Tapping it again picks another. It is kept on that phone only, at most 2048 px.
- Poster and Card now fade over each other and the cards below glide. The iPhone's page was a form, which gives a row its new height at once; it is a scrolling page now, and the layout is a `@State`, because `@AppStorage` can't be animated.
- Checks: no app tests were run, at the user's request. The iPhone's pictures were drawn on a Mac with made-up details and looked at. The new movement and Android's picture weren't looked at.

### 1.0 (build 245) and Android 0.28.1, the shared QR picture

- The poster is 4:5, 1080 × 1350 (before 3:4). The QR tile is 0.62 of its width (before 0.74), with even room around the bank, the QR and the name.
- Fine green waves lie behind it, over the chosen design and its glow. The line around the edge is gone. The card layout has both changes too.
- The picture's words are in Montserrat (SIL Open Font License, bundled in both apps). The app itself keeps the system font. The cards in the app didn't change.
- Checks: no app tests were run, at the user's request. The iPhone's picture was drawn on a Mac with made-up details and looked at; Android's was only built.

### 1.0 (build 244) and Android 0.28.0, bank QR on account cards

- **On the card.** A round QR button in the corner. With a QR it turns the card over in its place: the QR on white, the name and account number, and buttons to share, copy the number and edit. Without one it opens the Bank QR page. Tapping the rest of the card still opens the account, and a turned card turns back at a tap or after the next card comes. On the accounts screen only the open card has the button. Cash, credit cards and PayLater have none.
- **Reading.** Trekk finds the QR in any picture, on the phone (Vision on iPhone, ML Kit's barcode reader on Android). It keeps what the QR says and its colour, never the picture, and draws it anew, so it is sharp at any size. A logo in the middle of a bank's QR isn't kept. The name in a DuitNow QR fills in the name field.
- **Bank QR page**, also in Edit account: a live preview, Poster or Card, a background, name, account number and whether it shows, Change QR, Remove QR and Share QR. The shared picture is a PNG, 1440 by 1920 as a poster. Layout and background are remembered on the phone.
- `AccountExtra` has `qr`, `qrColor`, `holder` and `number`, which sync. An older version on the other phone drops them when it edits that account.
- Android works the QR's squares out itself (`PaymentQr.kt`), because Android has nothing for it.
- Checks: no app tests were run, at the user's request. On a Mac, Apple's reader read back 20 codes made by Android's code, from 1 to 2,331 letters, and the iPhone's reader and drawing were tried on sample pictures. Neither app was looked at on a screen.

### Android 0.27.1, reminders without opening Trekk

- After an update or a restart Android syncs before it sets its next reminder, so the iPhone's end date arrives without Trekk being opened.

### 1.0 (build 243) and Android 0.27.0, reminders on both phones

- **Payments.** A PayLater bill reminds at 9:00 on the provider's chosen day before it (3 unless changed), the day before and on the due date. Before, only the first. Money borrowed in Who Owes Who with a due date reminds 3 days before, the day before and on the day.
- **The iPhone's end.** Reminders come 3 days and 1 day before Trekk on the iPhone stops opening, on both phones. The iPhone saves the date as a synced item of kind `renewal`. The Mac now renews from 4 days before, so they only come when that failed.
- Android syncs before it shows a reminder, so what the other phone did meanwhile counts.
- Tests: none were run, at the user's request. The renewal reminder's test was rewritten for the two days and compiles.

### 1.0 (build 242), smoother schedule cards on iPhone

- Closing a month after Show all made months 7 and later jump to their final place, over the months still on their way. The Show all group had its animations switched off; now only its height folds.
- Opening and closing a card no longer lays its rows out again on every frame, and a plan's picture is decoded once.
- Android is unchanged.
- Tests: none were run, at the user's request.

### 1.0 (build 241) and Android 0.26.0, sign up and accounts that exist

- **Sign up never opens an account that exists.** With codes on, Create Account sent a code to any address, and the right code signed in to the account that already had it. Now the server is asked before a code goes out. The page stays and says under the email that there is an account, or that it signs in with Google. A code for an account made meanwhile signs nobody in.
- **Unfinished sign-ups can be finished.** The server counted every address that had once asked for a code as an account. `trekk_email_taken` now needs a username, a password or Google.
- **Accounts that only use Google.** Signing in with a password says that there is none yet. Forgot password sends the usual code and its page is then called Create a password. It is the same account, and Google keeps working.
- **The code page has no Verify Email button**, in sign up, a reset and Profile: the boxes check themselves. Resend stays.
- **"Did you mean …?" is gone** under every email field. It only compared the typed domain with common ones, never with other people's addresses, but it looked like it did.
- Server: migration `google_only` and the function `username` were deployed first. Older app versions keep working.
- Tests: none were run, at the user's request. The tests for the old behaviour were rewritten and compile. The two database functions were checked read-only against the existing logins, and the function `username` was asked about a made-up address and about the Google account of the report.

### 1.0 (build 240), amount and Clear spacing

- The iPhone transaction and loan forms size the large amount field to its digits, keeping Clear beside the amount as it changes.

### 1.0 (build 239) and Android 0.25.8, compact paid plan rows

- Paid groups by plan in both Month and Provider. Progress is shown as a count such as 5 of 9, next to the latest due date in Month or the lender name in Provider.
- Upcoming provider rows show the next due date beneath the instalment count.

### 1.0 (build 238), schedule collapse on iPhone

- Show less clips the extra months to their shrinking height so they stay above the button and Paid card.

### 1.0 (build 237) and Android 0.25.7, compact repayment schedules

- Month cards and Show less retract from the top edge. Provider and its Paid section show one row per plan with a picture, count and subtotal. A tap opens the plan schedule.

### 1.0 (build 236) and Android 0.25.6, a tighter Upcoming card

- The logos stand 14 pt from every edge of the card, where it was 26 above and below, and the card's corner runs round theirs.

### 1.0 (build 235) and Android 0.25.5, Upcoming like Loans & BNPL

- Upcoming rows are the rows of the Loans & BNPL card in Goals: same logo, text, room, and the amount on the right.
- The Record button left the rows. A payment is recorded from the row's page, or by holding the row.

### 1.0 (build 234) and Android 0.25.4, Upcoming rows

- Upcoming: name, amount under it, then one line with the due date and the number of instalments. Record stands beside them, in the middle.
- "Estimate" left the list. The plan's and the bill's page still show it.

### 1.0 (build 233) and Android 0.25.3, heading gaps and large amounts

- Upcoming, Bills' Details, report cards and Repayments: a link in a title row no longer adds space around it.
- Upcoming: the amount stands over Record, so that a large debt doesn't break the name and the lines under it.

### 1.0 (build 232) and Android 0.25.2, sliding amount digits

- The big amount of the transaction and loan forms slides each digit into place as it is typed and deleted.
- Android: more room above and below the big amount, as on the iPhone.

### 1.0 (build 231) and Android 0.25.1, amount in the middle and account on top

- The transaction form shows its amount big in the middle, like Loans & BNPL, with no card around it.
- Subscription and Bill forms have Account and Paid with below Category, still only with Show in Bills on. Nothing about saving or recording changed.

### 1.0 (build 230) and Android 0.25.0, categories from everyday words

- `EverydayWords` adds about 1,400 words, mostly food, with plurals. It is the same text in both apps and needs no internet.
- A note about food decides at petrol stations, in ride apps and at the cinema too, unless it describes a trip.
- Other never teaches. A saved payment in Other, without a category or with an automatic one follows its merchant and note again, and a learned name counts for the next alert.
- While typing, the on-device model reads what the words don't know.
- A closed form can't write its draft any more, and a draft older than an hour isn't brought back.

### 1.0 (build 229) and Android 0.24.1, cancelled drafts

- Cancel and completed dismissal discard the form draft, including late field updates. Leaving Trekk temporarily still keeps drafts, as does explicitly choosing Keep draft for a split.

### 1.0 (build 228) and Android 0.24.0, what is missing is said on its field

- Save scrolls to the field that is missing or wrong and says it right under it, in every form, instead of a card at the bottom, a dialog or a grey button.
- "Use a template" slides to a page of templates with icons, details and a search, in place of a dropdown.

### 1.0 (build 227) and Android 0.23.0, a plan corrected from screenshots

- Edit plan has "Update from TikTok screenshots". It takes over the lender's amounts and dates and lists what that changes before Save.
- Instalments that are paid keep their amount in every edit, also before their due date, so a payment still covers exactly what it did.

### 1.0 (build 226) and Android 0.22.0, ticks are said

- After Trekk ticks instalments by itself, "Marked as paid" lists the payment and what it covered, with OK and Undo.
- The first start also lists what was ticked before this.
- The notification of a logged payment says how many instalments it marked paid.

### 1.0 (build 225) and Android 0.21.2, sharper pictures

- An added logo is stored at 512 px instead of 256, as a JPEG unless part of it is transparent.
- Pictures are smoothed better when shown small.
- A picture stored before stays as it was until it is chosen again.

### 1.0 (build 224) and Android 0.21.1, an i read as "¡"

- Text read from a picture turns "¡" into "i" (plan screenshots, receipts, bill splits, statements).

### 1.0 (build 223) and Android 0.21.0, one payment for several instalments

- A bank payment to a PayLater provider ticks the instalments it covers when its amount is exactly what was due. It stays one transaction.
- Expenses from earlier ticks of those instalments are replaced by it, so nothing counts twice.
- A payment with more in it is offered when an instalment is ticked. Undo takes only that instalment off it.
- A plan can stand for several identical orders (Quantity).
- Both phones need this version: an older one drops these fields from a record it edits.

### 1.0 (build 222) and Android 0.20.7, a still category row

- A suggested category slides into its row, and nothing else moves.
- "Auto" stands under Category instead of on a row of its own.
- A Category row with nothing chosen has the same room as a filled one.

### 1.0 (build 221) and Android 0.20.6, categories that learn more

- Words now give subcategories (Setel is Transport, Fuel). Food stays Food.
- The note and a plan's item suggest a category, and earlier choices come first.
- When a plan's name says nothing, the on-device model reads its picture.
- Editing a plan keeps the extra sen on the last instalment.
- A long plan name stays clear of the menu button.

### 1.0 (build 220) and Android 0.20.5, one-line plan names

- Loans & BNPL in Goals shows each plan's name on one line with whole words, so the rows are equally high.
- Android's logos in that card are as large as the iPhone's.

### 1.0 (build 219) and Android 0.20.4, items on white

- A picture added to a plan, bill or subscription is cut out and put on a white background, on the phone.
- The crop page has a White background switch. An older picture is redone with Adjust, then Done.

### 1.0 (build 218), delete alerts

- On iPhone, deleting or disconnecting asks in a centred alert with Cancel, instead of a bubble over the page.

### 1.0 (build 217) and Android 0.20.3, even capitals and roomier Upcoming rows

- Names read from TikTok screenshots are written with even capitals. Abbreviations, model numbers and words like iPhone stay.
- Upcoming payments show the number of instalments, or what was paid, on a third line.

### 1.0 (build 216) and Android 0.20.2, loading animation

- A dot animation replaces the spinners, beside its words. It fixes the iPhone loader that sat above "Reading screenshots…".
- Cards filled in from screenshots appear one after another.

### 1.0 (build 215) and Android 0.20.1, clearer PayLater payments

- A PayLater payment shows its plan's picture and is titled with what was bought, everywhere payments are listed.
- Names filled in from TikTok screenshots lose sizes and sales words, and the on-device model picks the key words where it can.
- An item in a PayLater bill opens its plan. Edit plan marks paid instalments with a green tick. The TikTok logo has more room around it.

### 1.0 (build 214) and Android 0.20.0, plans from TikTok screenshots

- The form for a new instalment plan can be filled in from up to 10 screenshots of TikTok PayLater's Installment details and Order details. They are read on the phone and not kept. Figures count only when the instalments add up to the total. The form names what to check, and nothing is saved before Add.
- With a lender's total, the form shows that total's monthly amount and no longer says "No charges". Typing a monthly payment clears the lender's total.
- Words for skincare and perfume put such purchases in Life & Entertainment.

### 1.0 (build 213) and Android 0.19.7, heatmap tile transition

- Applying a Statistics filter displays its heatmap immediately with neutral tiles. The existing right-to-left reveal fills in the new colours once the graph is visible. The old grid no longer slides into or overlaps the new one.

### 1.0 (build 212) and Android 0.19.6, Spending Activity rollback

- Restore the previous heatmap animation. The entrance reveal plays when the heatmap enters view, and filter changes use the existing value transitions.

### 1.0 (build 211) and Android 0.19.5, Spending Activity filter reveal

- The heatmap replays its tile reveal when the Statistics filter changes. If the graph is offscreen, the animation waits until it comes into view.

### 1.0 (build 210) and Android 0.19.4, focused Spending Activity

- Short periods show square tiles in a five-month calendar context centred on the selected dates. Only elapsed dates within the selection can be inspected. Calendar-year padding stays blank and rolling years keep their cross-year labels.

### 1.0 (build 209) and Android 0.19.3, unified Spending Activity

- Every period uses week columns with numberless tiles. Narrow annual views show two consecutive bands. Only selected dates contribute to the colour and height scales. Drag to inspect the overview or briefly hold before dragging in zoomed or 3D views.

### 1.0 (build 208) and Android 0.19.2, adaptive Spending Activity

- Spending Activity follows the Statistics period and other filters. Short selections keep their month context, a calendar year uses a weekly overview, and longer ranges are explorable in sections. Filtered amounts, tiles and columns move to their new values.

### 1.0 (build 207) and Android 0.19.1, annual Spending Activity

- Spending Activity shows a rolling year regardless of the Statistics period. The cells reveal right to left on scroll, morph into the same 3D landscape, and support zoom and daily details.

### 1.0 (build 206) and Android 0.19.0, Spending Activity

- Statistics adds a month-by-month spending calendar that morphs into an interactive 3D view. Both modes follow the selected report period and filters.

### 1.0 (build 205) and Android 0.18.41, appearance animation timing

- The appearance reveal lasts 620 ms with gentler easing. iPhone clears the outgoing frame when the animation ends, and Android smooths the circle edge.

### 1.0 (build 204) and Android 0.18.40, appearance animation

- Dark and Light spread across More from the appearance switch while the moon and sun keep their existing motion. System reduced motion settings are respected.

### 1.0 (build 203) and Android 0.18.39, form notes

- Supporting notes below form controls and sections use the shared caption size.

### 1.0 (build 202) and Android 0.18.38, sign-in methods

- Profile shows the sign-in methods while it checks their status. Password actions have no On or Off subtitle, and the read-only Email code row is removed.

### 1.0 (build 201) and Android 0.18.37, profile card

- More gives Profile a larger avatar, stronger username and an accent chevron above the settings groups.

### Android 0.18.36, account card fold

- A returning account card slides into its slot in deck order, so cards below it cover it progressively.

### 1.0 (build 200), iPhone notification taps

- iPhone notification taps complete on the main queue to avoid a crash while opening Trekk.

### 1.0 (build 199) and Android 0.18.35, account actions and semantic icons

- Android moves account management into the More tile and simplifies the account transaction preview. iPhone destructive menu icons use the destructive colour.

### Android 0.18.34, account entry layout

- The expanded wallet enters from Home with its card and details in position from the first frame.

### Android 0.18.33, expanded account wallet

- Home opens the selected account already expanded with the other cards below its details. Back returns to the stack.

### Android 0.18.32, Android account navigation

- Android opens the selected Home account directly and fans out a compact stack when switching to Cards.

### 1.0 (build 198) and Android 0.18.31, account list and card typography

- Account lists use more compact rows. Monthly figures on account cards use smaller supporting text.

### 1.0 (build 197) and Android 0.18.30, account card proportions

- Home and Accounts cards use smaller logos and lighter supporting typography. The editor preview uses the Accounts proportions.

### 1.0 (build 196) and Android 0.18.29, Bill Split layout consistency

- Bill Split uses compact trailing amounts, grouped quantity controls and aligned item and adjustment headings. The Android budget limit shares the compact amount field.

### 1.0 (build 195) and Android 0.18.28, Bill Split form polish

- Bill Split centres the editable total, puts participant actions inline and presents discard in a centred dialog with Keep draft.

### 1.0 (build 194) and Android 0.18.27, simpler Bill Split

- Bill Split groups details, people, payment, shares and settlement in one form. By item shows receipt editing and advanced allocations. Other methods retain receipt drafts without reconciling them.
- Android aligns Bill Split and budget amount fields with trailing row values.

### 1.0 (build 193) and Android 0.18.26, compact budget cards

- Light budget tiles use a subtle status tint. Both appearances use shorter status wording, with the configured limit in budget details and editing.

### 1.0 (build 192) and Android 0.18.25, filled selections

- Light-mode selectors use a stronger accent fill with dark labels. Increased contrast uses a deeper fill with white labels in Light. Dark selections keep their existing colours.

### 1.0 (build 191) and Android 0.18.24, adaptive accent colours

- More → Accent colour offers seven presets, a custom hue, a Light or Dark preview and reset. Each device remembers its choice separately.
- Light mode uses softer selections with an outline, neutral icon backgrounds, clearer category marks and revised budget colours. The default Dark palette is retained. The grouped Other slice now differs from Uncategorised.

### 1.0 (build 190) and Android 0.18.23, edit actions and scrolling

- Edit actions use shorter labels. On Android, scrolling a form no longer opens the keyboard.

### 1.0 (build 189), transaction keyboard taps

- Tap outside inputs to dismiss the keyboard. Transaction drafts stay open during scrolling.

### 1.0 (build 188) and Android 0.18.22, native keyboard interaction

- Transaction suggestions sit above the keyboard, and forms use native keyboard dismissal.

### 1.0 (build 187) and Android 0.18.21, form keyboard

- Scrolling editable forms keeps the keyboard open. Transaction suggestions stay under their field.

### 1.0 (build 186) and Android 0.18.20, grouped dividers

- Grouped settings and category search dividers end at their content margins; Android account and filter groups follow the same convention.

### 1.0 (build 185) and Android 0.18.19, spending design

- The spending preview and breakdown use Trekk’s grouped lists, search and segmented sorting controls.

### 1.0 (build 184) and Android 0.18.18, spending breakdown

- Spending shows a compact preview with a searchable, sortable breakdown and transaction drill-down.

### 1.0 (build 183) and Android 0.18.17, PayLater logos

- Recognised PayLater accounts show the provider logo while retaining custom account icon choices.

### 1.0 (build 182) and Android 0.18.16, categories and account selectors

- Category overview cards show the category name and icon. Android account selector labels have clearer spacing.

### 1.0 (build 181) and Android 0.18.15, upcoming payments

- Upcoming payments have more room and grouped bill rows show each debt’s picture.

### 1.0 (build 180) and Android 0.18.14, simpler debt details

- Removed Cost and About Provider from plan details. Edit Plan retains the saved cost breakdown.

### 1.0 (build 179) and Android 0.18.13, debt details

- Debt payment information is organised in aligned columns, with a stacked layout for larger text.

### 1.0 (build 178) and Android 0.18.12, debt summary

- Debt details highlight the next unpaid instalment, its due status, repayment totals and configured payment account.

### 1.0 (build 177) and Android 0.18.11, account selectors

- Account selectors use rounded scrolling containers. Bill and subscription editing places Delete before Save.

### 1.0 (build 176), payment status alignment

- Paid and overdue status icons align with their text in bills and debt pages.

### 1.0 (build 175) and Android 0.18.10, budget details

- Budget details show the limit and remaining or over amount. Delete is in Edit Budget and leaves transactions intact.

### 1.0 (build 174) and Android 0.18.9, filter chip scrolling

- Active filters on Transactions and Statistics stay within the page and fade at edges with more choices.

### 1.0 (build 173), loan selector spacing

- Restored the original vertical spacing around the provider, tenure and paid-from selectors while keeping edge-to-edge scrolling.

### 1.0 (build 172), loan form sliders

- Provider, tenure and paid-from choices scroll to the rounded card edges. Other account sliders restore their previous behavior.

### 1.0 (build 171) and Android 0.18.8, budget and subscription actions

- Delete Budget is a plain action inside the card. Save and delete sit side by side when editing bills and subscriptions.

### 1.0 (build 170) and Android 0.18.7, budget details

- Tap the budget card on its detail page to edit it. Delete is inside the card.

### 1.0 (build 169), account sliders

- Account choices stay within the slider while scrolling, like provider and tenure choices.

### 1.0 (build 168) and Android 0.18.6, tidier bills

- Bill and instalment rows no longer show automatic payment wording.

### 1.0 (build 167) and Android 0.18.5, bill category icons

- Bills and subscriptions without a picture show their selected category or subcategory icon.

### 1.0 (build 166) and Android 0.18.4, account order and iPhone icon sizing

- Account selectors use the order set in Accounts. New, unplaced accounts follow in name order, and special options keep their places.
- The iPhone draws shared icons at sizes suited to the tab bar, actions, rows, pickers and budget rings. Subscription logos and debt images have more room and keep their proportions.
- Account order and balance checks passed on the simulators. Category pickers were compared on both platforms, and the iPhone tabs and budget rings were reviewed in Dark and Light.

### 1.0 (build 165) and Android 0.18.3, shared icons

- Both apps use the same rounded vector artwork for categories and subcategories, payment methods, app navigation, settings and actions.
- Saved category and account icon choices keep their existing keys. Colours, logos and cover images are preserved.
- Icon coverage and category selection passed on both platforms. The Android emulator also passed budget and update checks. Category picker screenshots were reviewed on both platforms.

### 1.0 (build 164) and Android 0.18.2, What's New in Trekk

- The update notice is short again and opens Trekk normally.
- After updating, What's New opens once when Home is ready. Scroll through the changes, including notes for skipped builds, and tap Continue. Earlier releases are in More → What's New.
- Android uses Trekk's text and surface colours throughout What's New in Dark and Light.
- The simulator and emulator verified skipped builds, acknowledgement on relaunch, and Dark and Light layouts. The emulator also checked the notification text and tap.

### 1.0 (build 163) and Android 0.18.1, clearer alerts and subscription payments

- Budget alerts show the budget and amount in the body. They warn at 80%, at the limit and when spending goes over. Tap to open the budget.
- Each newly installed build shows a release summary once. More → What's New has the full notes. PayLater reminders open Bills & Debt.
- When checking off a subscription, choose an existing expense if Trekk finds one. Undoing the link keeps the expense. Scheduled subscriptions wait when a nearby expense also matches the payer, amount and merchant. A later bank alert can still create a second expense.
- Tests passed for budget and bill rules on the iPhone simulator, and for Kotlin rules and budget and bill storage on the Android emulator. Notification appearance and taps on phones are pending.

### 1.0 (build 162) and Android 0.18.0, alerts are read again

- After every update Trekk goes back to the alerts it couldn't read, also those it had filtered, and records the payments the new version understands, with a notification for each. Before, this happened only when Trekk was opened and only for alerts in Review.
- A payment alert in a wording Trekk doesn't know is recorded when it plainly says that the payment went through and has one amount and one name. Everything else still waits in Review, and so do alerts like one the user dismissed or deleted.
- An alert that arrives late, for example after the phone was offline, is filed at the time written in it (Ryt Bank, Maybank FPX, AEON Bank).
- Tests: unit tests in both apps with the same made-up alerts, and the store tests on the emulator.

### 1.0 (build 161) and Android 0.17.7, Maybank FPX payments

- Maybank's alert for an FPX payment (an online shop paid through Maybank2u) is logged as an expense, with the shop, its category and Web payment. It used to wait in Review.
- An alert that waits in Review is recorded by itself when Trekk opens after an update that can read it. It stays when the same payment seems to be recorded already.
- "Unsuccessful payment of…" from Maybank is never taken for a payment.
- Tests: unit tests in both apps and the store tests on the emulator.

### 1.0 (build 160) and Android 0.17.6, smooth filtering

- Transactions: tapping a category, clearing a filter or changing the period moves without stutter. It looks the same as before, with much less work for each frame.
- iPhone: pages with many payments answer sooner, because the payments are read again only when one has changed.
- iPhone: the ring moves together with its card. It used to jump ahead and looked cut off for a moment, and its amount and percent started a little beside their place.
- iPhone: "Life & Entertainment" is no longer cut off beside the ring.

### 1.0 (build 159) and Android 0.17.5, search finds every detail

- Search finds a payment by anything about it: subcategory, category, shop, note, account, bank, kind, payment method, items, amount, date and time. Several words narrow it down, in any order. Accents, apostrophes and dashes make no difference.
- The same search in Transactions, its calendar, the expense pickers of bill splits, the category page and the logos.
- iPhone: opening Filtered alerts froze Trekk. Fixed.
- iPhone: Review Inbox, Filtered Alerts and CSV Import & Export show their titles again.
- Goals: the way to Bills & Debt stands beside the Loans & BNPL heading instead of in the middle of the card.

### 1.0 (build 158) and Android 0.17.4, Recurring tidied

- iPhone: the section titles stand on the left above their cards, and the page has a small title.
- Income, expenses and transfers have their own title and show only when there are some. The empty message and the swipe hint are gone.

### 1.0 (build 157) and Android 0.17.3, Maintenance

- Transport: Car Maintenance is now Maintenance, for any vehicle, with a tool icon. Payments that had it keep it under the new name.

### 1.0 (build 156) and Android 0.17.2, movement of the chart, folded cards and months

- iPhone: the spending chart changes between week, month and year point by point, like Android's since 0.17.1. At rest it looks as before.
- Android: a card that folds takes the cards below along with its edge. They used to be in their place at once, under the closing card. Bill splits fold the same way.
- Bills: another month slides in from the side it lies on, instead of the list fading out and in.

### 1.0 (build 155) and Android 0.17.1, a shorter Schedule and a calmer spending chart

- Schedule: Plan is gone. Month / Provider shows only when more than one plan has something left to pay.
- Months and providers are folded cards that open with a tap. The next month is open, and so is one with something overdue. Six show, the rest is behind Show all.
- Android: changing the spending chart between week, month and year moves each point of the line by itself, from left to right. A week without spending no longer blows the month's line out of the chart.
- For developers: a test agent (`.claude/agents/trekk-tester.md`), `test-iphone.sh` and `Android/test-android.sh`, and the testing workflow in CLAUDE.md.

### 1.0 (build 154) and Android 0.17.0, a Loans & BNPL form for each provider

- The form asks only for what the provider has: its own tenures and charges, and no down payment, discount or lender's total for SPayLater, TikTok, Atome, Grab, Lazada and Boost. Another lender keeps every field.
- Usual charges, first payment and late charge of each provider, each with its source. None was compared with a real checkout.
- Charges stay as saved. A plan at 0% used to open again at 1.50% a month.
- A plan can have a subcategory, and its payments carry it.
- Provider logos instead of initials. Compare rates removed.
- Goals has a Loans & BNPL card to add a plan, open one and see what is due next.
- Tapping a budget opens it like a Statistics card, with Edit Budget, Delete Budget and its payments.
- Paid instalments have a green tick.
- The selectors of Bills & Debt and Schedule scroll away instead of lying over the rows, and nothing shows through the title of a form. iPhone: Schedule no longer goes blank when it is grouped another way after scrolling.
- Server: new optional column `extra` on `pay_later_purchases`.
- Tests: unit tests in both apps, store tests on the emulator, UI tests of loans, bills, budgets, form drafts and Appearance on the simulator, and every provider's form looked at.

### 1.0 (build 153) and Android 0.16.0, Bills & Debt redesigned

- Bills: what is left to pay in the month, then the bills with overdue ones first, and what is paid folded away. Overdue bills from earlier months show too. Details has the month by account.
- Debt: the total owed, the next 30 days and what is overdue; the next payments with a Record button; a card for each debt; completed ones folded.
- A page for each plan with what remains, its facts and one Record payment button. The schedule, payments and cost unfold.
- Repayments: the chart of the coming months, 7, 30 and 90 days, budget, debt service ratio and cash forecast. The full schedule can be read by month, provider or plan.
- Headers scroll away with their section, also in Recurring, Who Owes Who and Bill Splits on the iPhone.
- Paying one plan early pays that plan, not the provider's oldest one. Settling in full is saved in one go. A late charge can't be added twice. The coverage of an account counts its loan instalments.
- iPhone: a form opened from Bills & Debt keeps what was typed when you look something up in another app. Most of them came back empty before.
- Home and Bills & Debt use the same figures. No stored data changes.
- Tests: unit tests in both apps, store tests on the emulator, UI tests of bills, loans, form drafts and Appearance on the simulator, and every page looked at with made-up debts.

### 1.0 (build 152) and Android 0.15.5, Trips and Reminders removed

- More no longer has Trips and Reminders, and so no Planning group.
- Reminders that were already planned no longer arrive. Reminders for PayLater bills and for renewing the iPhone app stay.
- Trips and reminders saved before stay stored and are not read. No payment changes.
- Not tested, at the user's request; both apps and their tests were built.

### 1.0 (build 151) and Android 0.15.4, one movement when a payment is added or deleted

- After saving, editing or deleting a payment, the chart, the amounts, the account card and the list glide together from their old state to the new one. After a form they wait until it has closed, so the change can be seen.
- The same in Transactions, Statistics and its pages, an opened account, Trips, Who Owes Who, bill splits and loans. Income doesn't move the spending chart, and another filter or period changes the charts at once, as before.
- iPhone: deleting a payment no longer makes Home jump and stutter.
- Every icon has the same background, for income too.
- A negative balance on an account card has room between the minus and RM, and its digits turn the short way.

### 1.0 (build 150) and Android 0.15.3, two subcategories removed

- Life & Entertainment no longer has Alcohol, tobacco and Lottery, gambling.

### 1.0 (build 149) and Android 0.15.2, Stationery

- Life & Entertainment has Stationery again, as a subcategory of its own.

### 1.0 (build 148) and Android 0.15.1, fewer subcategories

- Subcategories that said nearly the same became one. Life & Entertainment has 13 instead of 30: Clinic, Pharmacy, Dental and Eye Care are Health care, doctor; Haircut, Skincare, Cosmetics, Spa & Massage and Toiletries are Wellness, beauty; and so on.
- The same in Transport, Shopping, Home, Subscriptions, Family, Finance and Income, for example Road Tax & Insurance, Repairs & Tools, Fees & Fines.
- Payments with an old one show the one it became. Subcategories the user made or renamed stay as they are.
- Update both phones.

### 1.0 (build 147), a smooth swipe

- iPhone: swiping a payment, on every list, follows the finger on every frame instead of every second or third, doesn't jump at the start, and closes without shooting past its place.

### 1.0 (build 146) and Android 0.15.0, Life & Entertainment, tidier form rows, Money Plan removed

- A new main category, Life & Entertainment, with 13 subcategories from Health care to Lottery. Health, Personal Care, Entertainment, Travel, Education and Gifts & Donations became part of it: their payments keep their subcategory or get the matching one, and finer ones such as Haircut stay. Their budgets became one, with the limits added up. Subscriptions stays a category of its own.
- In forms, the icon of a category and of a payment method stands on the right of its name, always in the same place. None has an icon too.
- iPhone: the payment method row no longer disappears while its menu is open.
- Money Plan is gone, and with it Need or Want in a category. Nothing else used them.
- Update both phones.

### 1.0 (build 145), swiped payments stay in their card on report pages

- iPhone: in Statistics and behind a report line, a swiped payment slid out over the edge of its card. It now stays inside and fades, as everywhere else.

### 1.0 (build 144) and Android 0.14.0, subcategories, swipe to delete everywhere, payment method icons

- Subcategories: a payment can sit in Transport or in Transport → Fuel. Choose the main category first, then a subcategory or the category itself. Each subcategory has its own icon, and the user can add, rename and remove them. Totals and budgets count a payment once, in its main category. Filters and reports know subcategories. New ones are added to existing categories by themselves.
- Every list of payments can be swiped to delete: Home, an opened account, Statistics, reports, trips, Who Owes Who and PayLater payments (Reverse) are new. Delete is a calmer red, less rounded and further from the amount.
- Each payment method has an icon, in the form, templates and bills.
- Removed: Can I afford it? and Spending insights. The 90-day forecast stays.
- Update both phones: an older version drops the new subcategory fields of a record it edits.

### 1.0 (build 143) and Android 0.13.5, one way to swipe and delete

- Both phones: a swipe to the left shows a red Delete and stops there. A tap on it deletes, without another question. This is the same for payments, templates, categories, learned names, savings goals and recurring items.
- A swiped payment stays inside its card and fades towards the edge. When it is deleted it fades out, and the card closes over the gap.
- Android: a touch anywhere else closes an open row, as on the iPhone.

### 1.0 (build 142) and Android 0.13.4, swipe to delete, a keyboard that closes, a tidier transaction form

- In Transactions, its calendar and New Transactions a payment is deleted with a swipe to the left. The iPhone then shows Delete, Android asks first. On Home a payment is still held.
- In every form the keyboard closes with a drag, or with a tap outside the line being typed in.
- Transaction form: Split this transaction, Items and Leave out of spending are one card, and Delete and Save as Template stand side by side. The distance between cards is the same in all forms.
- Removed: "Type it: lunch 15 at mamak", with its rules. Templates stay.

### 1.0 (build 141) and Android 0.13.3, calmer colours, one look for forms, smoother movement

- Less orange. What is chosen is cream in Dark and dark brown in Light, so bank logos stand out. Main buttons are a soft peach, chosen values are grey, and the orange itself is a shade quieter.
- Every form looks like the Subscription form: cards without lines, and accounts are chosen by their bank's logo.
- A transfer shows both accounts with their logos and swaps them when the same one is chosen. It no longer shows merchant, payment method or Split this transaction. Income says Received from and Leave out of income.
- The account cards open without a jump, selectors slide in one piece, budgets make room while one is dragged, and the iPhone's Transactions title no longer overlaps. Android shows the day under the Transactions title.
- Removed: Item Prices, the sentence under Leave out of spending, and the Original row under the merchant. The original name is still kept and found by search. Items on a transaction stay.

### 1.0 (build 140) and Android 0.13.2, a notification when an update has arrived

- After an install both phones show "Trekk updated" with the build or version, also while Trekk is closed. A tap opens Trekk.
- iPhone: `install-iphone.sh` starts Trekk in the background after installing, because iOS doesn't tell an app that it was updated. This also moves the renew reminder to its new date. Every install by hand is announced, also with the same build number. The Mac's renewal of the same build says nothing.
- Tests: an update over an installed copy on the Android emulator, and on the iPhone simulator a new build, the same build again and a normal start. No test suites were run.

### 1.0 (build 139), Transactions title during scrolling

- The date beside the menu updates on its own when the top day changes. Before, each date change rebuilt the list and its navigation configuration during the native title transition.
- A simulator scroll sequence with 1,200 synthetic transactions reduced Transactions screen builds from 38 to 2. The expanded and compact title states and the Statistics header were checked on the simulator. The intermittent overlap still needs confirmation on the iPhone.

### 1.0 (build 138) and Android 0.13.1, budget preview and order

- Goals shows the first three budgets in the saved order. Show more opens every budget, and a lone tile fills its row.
- Hold a budget and drag it onto another to move it. The order saves on drop and syncs across phones. Screen readers offer Move earlier and Move later.
- Budget icons keep their category symbols and use muted sage within the limit or soft coral when over, matching the progress ring and remaining amount.
- Targeted checks covered expanding and collapsing, touch reorder, relaunch, simulated sync and contrast in both appearances. Real-phone sync and drag feel are for manual verification.

### 1.0 (build 137) and Android 0.13.0, smart names

- Names from bank alerts, Apple Pay, statements and imported files are tidied: known brands and the companies behind them, people without the father's name, and everything else in title case. Branches stay ("KFC Tapah").
- Renaming such a payment teaches Trekk the name for the next ones and the earlier ones, on every phone of the account. More → Learned Names lists them.
- The original name is kept, shown in the form and found by search. Older payments are tidied too, except names the user typed.

### 1.0 (build 136) and Android 0.12.16, cropping pictures and calmer forms

- A logo for a subscription, bill or loan, and the profile picture, open a crop page: pinch, drag, see how it will look, confirm or cancel. Adjust opens it again later. Pictures now fill their place without bands.
- The Subscription and Bill forms are three calm cards without lines or explanations, and accounts are chosen by their bank's logo.
- The Loans & BNPL form uses the same parts and lost most of its explanations.

### 1.0 (build 135) and Android 0.12.15, calmer budgets

- Each budget says less: its name, what was spent, and one line with what is left or how much is over.
- Four budgets stand two by two. More than four fold away behind Show more.
- Adding, deleting, Show more and Show less are one smooth movement: the words stay inside their card, and what is below moves along.

### 1.0 (build 134) and Android 0.12.14, one selector everywhere

- Every place that used the grey pill selector now has the orange one that slides, on both phones: subscriptions and bills, loans, Bills & Debt, accounts, recurring items, templates, debts, splits, categories, net worth and Smart Automation.

### 1.0 (build 133) and Android 0.12.13, budgets that fill their card

- One budget is as wide as the card, two or three share it equally, and more fold away behind Show more and Show less. They glide to their new size when a budget is added, removed, shown or hidden.
- Each says its name, what was spent (largest), the budget, and what is left or how much is over, without a slash. Green, yellow and red tell how it stands, with a sign and words beside the colour.

### 1.0 (build 132) and Android 0.12.12, the type selector of a transaction

- Expense, Income, Transfer and Refund stand in one bar with moderately round corners and no card around it. The chosen one is orange and slides to its place, as in the period panel of Statistics.

### 1.0 (build 131) and Android 0.12.11, forms keep what was typed

- Going to another app and back no longer empties the Add Subscription form. iOS built the form again because it was opened from a row of a list. Adding or editing a loan, editing a loan payment, splitting a transaction and adding an account inside a bill split had the same mistake.
- Forms also survive the phone closing Trekk in the background: transactions, subscriptions, bills, recurring items, accounts, budgets, goals, categories, templates, reminders, trips, debts, PayLater, net worth items and Money Plan, on both phones. What was typed goes when the form is saved, cancelled or swiped away.
- It stays with the person who typed it, and is dropped when the record was changed or paid meanwhile, so an old form can't undo that.

### 1.0 (build 130) and Android 0.12.10, all budgets in one card

- Goals shows one Budgets card as wide as the page, with the budgets in a row inside it. Swipe sideways to see more; the overall budget comes first. Add in the card's corner makes another one.
- The glow around the rings is gone.

### Android 0.12.9, lists and cards that move like the iPhone's

- Changing the period or a filter no longer makes lists jump. New rows fade in where they belong, removed ones fade out where they were, the others glide to their places, and the card's edge goes with them. This works in Transactions, Statistics and its pages, Goals, Recurring, Debt, Reminders, Trips, Who Owes Who and the other lists.
- Chips, the filters that fold open, bill splits, the opening balance fields, the period selector, the category ring and the Appearance switch use the iPhone's springs.
- Frame times on the emulator are the same as before, in a year of made-up payments.

### 1.0 (build 129) and Android 0.12.8, a line through the touched bar

- Touching a bar in Statistics, Spending, Income, Cash Flow or Monthly Report draws a line through it, with its day and amount right above the line, also on days without anything. The phone ticks from bar to bar. The balance and net worth lines get the same line.
- The dashed grid is back in Home's spending chart.

### 1.0 (build 128) and Android 0.12.7, spending card on Home

- The Spending Trend card starts with what was spent this week, month or year. The amount rolls when the period changes, and a small label compares it with the same days of the period before. The dates and the vertical lines are gone, and the chart is as wide as the card. It draws itself once when it is first seen.
- Android: the glow around the line is a real blur, like on the iPhone, instead of a wide band with hard edges.
- Total Income and Expenses are gone from Home. Budget Remaining stays when there is an overall budget. Income is on the Statistics tab.

### 1.0 (build 127), smoother filter panel and the right payment deleted (iPhone only)

- The panel with the period and filters follows the finger from where it is caught, is drawn at the screen's full rate and stops without swinging back. Measured on a simulator recording: no movement in the wrong direction at the end.
- Fixed: holding a payment in Home's Recent Activity and tapping Delete removed the first payment of the card, whichever was held. The same kind of menu in Trips, Who Owes Who and the PayLater payment lists was changed too. Transactions was not affected.

### 1.0 (build 126) and Android 0.12.6, budget cards

- Budgets are tiles, two in a row, with the overall budget across the page: a ring around the category's icon shows how much is used, then what was spent, what is left and how much that is a day. Over the limit the ring is closed in the warning colour. Delete is in the budget's form; on Android holding a tile offers it too. Looked at on simulators.

### 1.0 (build 125) and Android 0.12.5, category colours and rings

- Charts and icons use each category's own colour, also in Light, where the icons were almost black.
- Statistics → Spending and Income have a ring to touch: a tap or a moving finger picks a category, the middle shows its amount and share, and the bars above show only that category. The bars are made of their categories, and each row has a bar for its size. All lists stay. Trips and Monthly Report have the ring too, and the one on Transactions can be touched. Looked at on simulators.

### 1.0 (build 124) and Android 0.12.4, rolling numbers

- Numbers that follow a filter, a search or a period roll to their new value, digit by digit: up when they grow, down when they shrink. In Statistics and its pages, Transactions, the filter count, the calendar, Bills, Monthly Report, Money Plan and Net Worth. Before, the old and the new number faded through each other. Looked at on simulators; the feel is left to the user.

### 1.0 (build 123) and Android 0.12.3, account logos and chart grids

- Balance, Spending and Net Worth use the account card logo or chosen icon. Spending, Income and Cash Flow bar charts have horizontal guides and dashed date guides. UI verification left to the user.

### 1.0 (build 122) and Android 0.12.2, custom date labels

- The From and To dates in Statistics and Transactions use the same semibold style as “This month”. The native calendars and date limits are unchanged. UI verification left to the user as requested.

### 1.0 (build 121) and Android 0.12.1, Bill Splits in More

- Open Bill Splits from More → People. Removed the shortcuts from Home and Bills & Debt. Existing transaction actions and balances in Who Owes Who still open their splits.

### 1.0 (build 120) and Android 0.12.0, Bill Splits

- Scan one or more receipt images, enter a bill, or start with an existing expense. Check the extracted text, then allocate quantities and charges or use equal, uneven or percentage shares.
- Preview, copy or share a breakdown. Record partial payments and refunds, link logged payments, and review changed balances after an edit.
- Spending, budgets and categories count your own share at purchase. Cash flow and balances follow actual payments. Net worth includes outstanding split claims. Past splits keep their original treatment.
- See BILL_SPLITS.md for test results and outstanding device checks.

### 1.0 (build 119) and Android 0.11.7, more categories and a better choice of them

- **A shop's own words decide first.** "Hair", "barber", "spa", "laundry", "florist" and about 320 more words, English and Malay, now lead to a category. Before, no word covered a hair salon and no category fitted, so the on-device model guessed Entertainment from "Studio".
- **The on-device models get more and may guess less.** They see each category with its subcategories and must name the word in the shop's name they went by. If that word isn't in the name, or says nothing ("Studio", "Enterprise"), the payment stays in Other. Payments in Other are asked about once more.
- **Eight new categories**: Home, Personal Care, Travel, Education, Family, Gifts & Donations, Finance and Income. Nearly all have subcategories. Existing data gets them once, without duplicates, and nothing the user made or deleted is changed.
- **Choosing a category** opens a page of coloured icons with a search that also finds subcategories, everywhere a category is chosen. Subcategories are chips under it.
- **Every category has its own colour** instead of the same orange, unless the user picked one. Eight more colours to pick from.
- **Money in** goes to Income instead of a shop's category.
- Tests: all 379 iPhone unit tests and all Android ones passed, and the Android store, sync, period panel and picker tests on the emulator. On the iPhone simulator the UI tests of the picker, transaction details, Appearance, filters, loans, Bills and planning passed. Three runs failed first while the Mac was overloaded or just after launch, and passed when repeated. The picker was looked at on both, on the iPhone in Dark and Light. The on-device models can't run on the Mac or the emulator, so their answers weren't tried. VoiceOver and TalkBack weren't tried either.

### 1.0 (build 118) and Android 0.11.6, plain empty pages

- **Clear All and Show All Time are gone** from Transactions when nothing is found. The chips above and the period panel do the same.
- **Every empty page shows only its icon and title**, without an explanation under it, on both phones. So do Compare rates and the Loans & BNPL card.
- No tests were run, at the user's request.

### 1.0 (build 117) and Android 0.11.5, Transactions over the tab bar

- **Transactions covers the tab bar on the iPhone**, as it already did on Android, so it shows more payments. The back button or a swipe returns to the page it was opened from, and the bar is already there. It has its own + again.
- **The Home button always shows Home.** Before, Transactions stayed open inside the Home tab.
- **The period panel rises** when Transactions opens, on both phones.
- Tests: the UI tests of the period panel, transaction details, filters, Bills, account cards, Appearance, planning and Backup & Sync passed on the iPhone simulator, and the period panel test on the Android emulator. The transaction details test failed twice while the Mac was overloaded, then passed three times alone. The tests found that screen readers could still reach the tabs behind the page, which was fixed. The movement was recorded on both simulators. No unit tests were run. VoiceOver itself and Reduce Motion weren't tried.

### 1.0 (build 116) and Android 0.11.4, the period panel slides at a change of tabs

- **The panel at the bottom of Statistics** slides down behind the tab bar when the user goes to another tab, and comes up again on return. Before, it vanished at once. Transactions does the same on the iPhone.
- The bar that says what was logged moves with it.
- No tests were run, at the user's request. Recorded and looked at on both simulators: leaving with the filters closed and open, from a page behind a card, from Transactions and from a page without a panel.

### 1.0 (build 115) and Android 0.11.3, opening cards and one look for both phones

- **Statistics cards open into their page** and the page goes back into the card. The charts draw themselves as it opens.
- **The Statistics pages look the same on both phones.** Android's pages have a round back button and a centred title, and its Income page shows the payments with their dates in one card.
- **Big amounts** stand on the left under their label, not on the right.
- **The tab bar stays** on every iPhone page, so it no longer pops in after swiping back. Transactions uses the tab bar's +.
- **Filter choices stay on one line**, such as "Entertainment" on the Xiaomi.
- **Appearance has a switch** with a moon and a sun that change places.
- Tests: the chart drawing test, the UI tests of the period panel, transaction details and Appearance on the iPhone simulator, and all 107 Android unit tests and lint passed. The other iPhone tests and the Android emulator tests weren't run, at the user's request. The movements were recorded on both simulators with made-up data. VoiceOver, TalkBack and Reduce Motion weren't tried.

### 1.0 (build 114) and Android 0.11.2, tidier filters

- **The open filter panel is a short list** instead of chips of every bank and category. The four types stand in one even row. Accounts, Categories, Amount, Sort and Saved filters each show what is chosen and open in place, one at a time, into two aligned columns with a tick.
- **No filter button** beside the period: swipe the panel up or tap its handle. The period has the whole width.
- Looked at on simulators in Dark, Light and very large text with made-up data. No tests were run, at the user's request.

### 1.0 (build 113) and Android 0.11.1, neutral colours and accessibility

- **The orange glow in the corner is gone** from every page. Dark is #181818 with #242424 cards, Light #F5F5F5 with white cards. Account cards and charts keep their gradients.
- **One set of colours per app**, named by their job and with the same values on both. No colours are written in the screens; the account cards, category colours and Google's logo keep their own.
- **Contrast is measured.** 4.5 for text and 3 for icons, controls and charts. What failed before: white on orange buttons (about 2.5), placeholders (2.5 in Dark, 1.7 in Light), the last chart grey (2.3), burnt orange and red on raised surfaces, white on the green of the code page, ticks on category colours, page dots, tags, and the system's grey for headings, footers and values in Light (about 3.3).
- **Increase Contrast** on the iPhone and the contrast setting of Android 14 and later give stronger text, accents and borders.
- **Very large text:** a payment's amount goes under its name, so the name isn't cut to two letters. The trend's day names fit.
- Category colours have names for screen readers, and chosen icons and colours are marked as chosen.
- Tests: all 373 iPhone and 106 Android unit tests, lint, seven iPhone UI test classes (both appearances and switching among them) and 11 Android emulator tests passed. The transaction details test failed twice in five runs: once two characters it typed at machine speed were lost while the Mac was overloaded, once its first tap came while Trekk was still opening. The other three passed. Looked at the main pages, forms, login page and panel in Dark, Light, large text and, on the iPhone, Increase Contrast, with made-up data. VoiceOver, TalkBack and Reduce Transparency weren't tried.
- Known limits: iOS draws its own red Delete button, switches and disabled buttons. A form field is told apart by its label and fill, with a strong border only under Increase Contrast. On account cards with a very bright design the figures near the glowing corner stay below 4.5.

### 1.0 (build 112) and Android 0.11.0, Statistics tab and period panel

- **Statistics** replaces Transactions in the tab bar. It has a card for Balance, Spending, Income and Cash Flow, each with a small chart and its own page, compared with the period before. It takes over what More → Reports did, with CSV and PDF in its Share menu.
- **Transactions** is a page of its own without the tab bar, opened from Home's Recent Activity and from More. Swiping back returns. It opens on This month, and the ring and list always show the same payments.
- **Period panel** at the bottom of both: swipe between the last days, the calendar and own dates; pull it up for every filter. It replaces the date button, the Date Range card and the Filters button.
- A period that runs over two years names both.
- Fixed while testing: VoiceOver could reach the closed filters, and with the keyboard open the Filters button couldn't be used in UI tests.
- Tests: all 371 iPhone and 103 Android unit tests, seven iPhone UI test classes, and 35 Android emulator tests passed. Looked at in Dark, Light and large text on simulators with made-up data. VoiceOver, TalkBack and a real 120 Hz phone weren't tried.

### 1.0 (build 111) and Android 0.10.11, equal buttons in Profile

- Delete Account is on the left and Sign Out on the right, both the same size. The colours stay.
- Only built, not tested, at the user's request.

### 1.0 (build 110) and Android 0.10.10, one Profile page

- **Profile and Account & Security are one page**: picture, username, email, ways to sign in. Backup & Sync leads there too. On the iPhone everything fits without scrolling.
- **Sign Out and Delete Account** are next to each other. Sign Out is wide and orange, Delete Account smaller and grey, with a gap between them. Both still ask first, and deleting also needs Face ID or the phone's lock.
- The words about what deleting removes stand in its question, where they are read, and are the same on both apps.
- Android shows the password once, not twice.
- Tests: one throwaway account on the iPhone simulator from sign-up through Profile, Sign Out and signing in to Delete Account, against the live server; the expired login; Android's 97 unit tests, lint and 10 page tests, one of them new. Looked at in Dark, Light and with large text on the iPhone, and in Dark on Android.

### 1.0 (build 109), Google's logo in Account & Security

- The Google row on the iPhone shows Google's own logo instead of a globe, as Android already did.
- Tests: looked at on the simulator. No suites were run for this small change.

### 1.0 (build 108), Connect Google keeps asking until the page opens

- On the user's iPhone, build 107 still said "Google couldn't sign you in": iOS refused Google's page although Trekk had waited for Face ID to close. Trekk now asks again for up to 15 seconds, also when signing in with Google. If the page never opens, it says that.
- Tests: all 364 iPhone unit tests. On the simulator, with Notification Center pulled over Trekk after Face ID, iOS refused 35 times and Google's page opened as soon as Trekk was in front. No real Google account was connected. Android wasn't changed.

### 1.0 (build 107) and Android 0.10.9, the logo leads into Home, Connect Google works, and empty pages are centred

- **After signing in** there is no "Getting your data…" page any more. The logo moves to the middle of the screen and hovers there while the data comes. Then it comes closer, its dashes grow past the edges, and Home is behind it.
- **Connect Google** on the iPhone did nothing after Face ID: Google's page was opened while Face ID's own was still leaving, iOS refused, and Trekk took that for a cancel. It now waits, and a page that can't open says so.
- **A Google account that is someone else's** can't be connected, also when that person signs in with the same address but never connected Google. Trekk disconnects it again and says why, under Google.
- **Empty pages** say so in the middle. Accounts has one Add account button, on the page. In Debt everything is added with the Add button of Loans & BNPL, and the button at the top records a payment.
- Tests: all iPhone unit tests and the UI tests of these pages, Android's unit tests and 36 login and data tests on the emulator, the database test, and every answer of the live function `account` with test accounts deleted afterwards. The way into Home was recorded in Dark and Light, with and without a connection, and every empty page was looked at on both apps.

### 1.0 (build 106) and Android 0.10.8, a reset that can't arrive says why

- Asking for a new password with an email that was never verified, or that no account has, opened the code page and waited for an email that never came: Supabase answers "fine" and sends nothing. Trekk now asks its own server function first and says why under the email.
- Only accounts made before the mail service was on (26 December 2026) can have an unverified email. Verify in Account & Security solves it.
- Tests: 36 login tests on the iPhone, Android's 26 login tests on the emulator, the database test, every answer of the live function, and the two messages on the iPhone simulator. A real reset email arrived, and its code worked.

### 1.0 (build 105) and Android 0.10.7, Verify no longer moves the page

- Tapping Verify in Account & Security moved the whole page up and down and dimmed it, as the user filmed. Now only the word becomes a spinner, and what went wrong stands under the email, in its card.
- "Trekk can't send emails yet." replaces words that sounded as if the address were wrong.
- Tests: looked at on the iPhone simulator. No suites were run for this small change.
- On the server, 26 December 2026: the mail service is on. Verify, the code at sign-up, changing the email and connecting Google now show in both apps, without an update.

### 1.0 (build 104) and Android 0.10.6, a cleaner sign-in page and code boxes

- **The first page is the sign-in form**, with the moving logo above it and Google below. Fields have their name above them. Sign up keeps its three pages and its bar.
- **Mistakes** stand right under the field they are about, on the left, and go away when something is typed.
- **The code page** has six boxes: digits rise in, the boxes flow together into "Verifying", and that turns green, or opens again in red and drops the digits. Used for sign up, a reset and Verify Email.
- Build 103 was on the iPhone for a few minutes before it, without the last fixes to the code boxes.
- A tap anywhere in a field's box starts typing, and screen readers say the field's name also when an example stands in it.
- Tests: looked at on simulators, the animation frame by frame. On the iPhone simulator one throwaway account went from sign up through a wrong and a right code, signing out and in, to deletion, against the live server. The test suites were not run, at the user's request.

### 1.0 (build 102) and Android 0.10.5, Verify for the email

- **Account & Security has Verify** beside an email that isn't verified yet. It sends a 6-digit code and opens a page for it; the right code verifies the email. Leaving to read the email and coming back doesn't send another one.
- It can't send anything until the mail service is set up (`supabase/setup-login.py`), and says so until then. It works from that moment on, without an update.
- **Backup & Sync** on Android has the iPhone's layout.
- **Privacy & Data** is gone from More.
- Tests: the login tests on both apps, with new ones for this. On the iPhone simulator a throwaway account was verified against the live server with a code put there by hand, and deleted. A real email was not tried.

### 1.0 (build 101) and Android 0.10.4, sign-in links where people expect them

- "Already have an account? Sign in" and "Don't have an account? Sign up" stand under the main button, also while the keyboard is open. "Forgot password?" stands on the right under the password.
- Tests: the walk through every sign-in page on the iPhone simulator and the 8 page tests on the Android emulator, which also cover the three sign-up steps of build 100.

### 1.0 (build 100) and Android 0.10.3, sign up in three steps

- Sign up asks for one thing per page: email, password, username. A three-part bar at the top shows how far along it is.
- An email that already has an account is noticed on the first page. Going back keeps what was typed.
- Built only, not tested, at the user's request.

### 1.0 (build 99) and Android 0.10.2, less text on the sign-in pages

- Gone: "(8+ characters)" in the password fields, "Only works for a confirmed email.", the line under the title of the first page, and the instructions after asking for a reset. A password that is too short still says so after Continue.
- Built only, not tested, at the user's request.

### 1.0 (build 98) and Android 0.10.1, a normal sign in and sign up

- **The first page has two buttons:** Sign in with Google, and Sign in with email or username. Sign up is a link below them.
- **Sign up is two short pages:** email and password, then the username. The email or the username signs in afterwards.
- **An account is needed.** "Continue without an account" is gone. What was recorded without one stays on the phone and is offered to whoever signs in next. After Delete Account the sign-in page opens and the phone's data waits there too.
- **Passwords need 8 characters.** The most common ones (password, 12345678) are refused.
- **Less text.** Hints, notes and reassurances on these pages are gone; only mistakes are explained.
- The email isn't confirmed yet, because no mail service is set up. Account & Security shows it as "Not confirmed", and it can't be used to reset the password. The person who really owns the address can still sign in with Google, which opens their own account.
- Tests: 362 unit tests on the iPhone and five UI tests (every sign-in page, a real account from sign-up to deletion, an expired login, Appearance, form drafts). On Android the unit tests, 35 login, space and page tests on the emulator, and two against the live server. The accounts made for this were deleted.

### 1.0 (build 97) and Android 0.10.0, accounts done properly

- **Create Account works.** The link to it was hidden by the keyboard, so "Continue without an account" was the only way on and people ended up at Home as a guest. The first page now has Create Account and Log In as buttons, each with its own pages, and nothing but the guest link reaches Home without signing in.
- **Sign up with an email:** address (with "Did you mean…?" for a likely typo), a 6-digit code, then a username and a password typed twice. Closing Trekk to read the email doesn't lose the step. It shows once a mail service is set up; until then a username and a password make an account.
- **Forgot password** sends an email with a link and a code, then asks for a new password and goes back to Log In. Before, Trekk only advised to log in with Google.
- **Password fields** delete one character at a time. iOS emptied the whole field at the first key after coming back to it. An eye shows the text and keeps the cursor. New passwords need 15 characters and nothing else.
- **Everyone has their own data on the phone.** Each account and the guest have a separate store and settings. Switching no longer removes or replaces anything, so the question about it is gone. Changes that never reached the account wait for that person.
- **Guest data stays apart.** After signing in Trekk asks once whether to copy it to the account; Backup & Sync offers it later.
- **Account & Security** in Profile: username, email, password, ways to sign in, Sign Out, Delete Account. Profile shows the verified email, and guests get Create Account and Log In there.
- **Privacy & Data** in More replaces "What gets uploaded?". The text of a bank alert is no longer uploaded once its payment is confirmed.
- Fixed on the way: a sync still running for one person could sign out the next, or reuse their login; reminders are now cleared before the server is asked; an account's name and picture are no longer replaced by a guest's.
- Tests: 361 unit tests and the sign-in UI tests on the iPhone; on Android the unit tests and the emulator tests. Against the live server on the simulator, with new accounts deleted afterwards: sign-up with a code, wrong code, restart in between, signing out and in, reset by link, updating from build 96, and guest data. Codes and links were put on the server by hand: real emails need the mail service first (`supabase/setup-login.py`).

### 1.0 (build 96) and Android 0.9.20, a new sign-in page

- **The logo moves.** Small dashes drift in a swirl, gather into the Trekk logo and drift apart again. With Reduce Motion (Android: animations off) the logo stands still.
- **Much less text.** One title, one line, "Continue with Google" with Google's logo, "Use a username" and "Continue without an account". What used to be explained on the page is behind "What gets uploaded?" and "Forgot password?".
- **One short form** for logging in and creating an account. The pages slide, and the main button stays: it rides up with the keyboard, changes its label, and lights up when the fields are filled in.
- Backup & Sync opens the same page instead of having its own forms.

### 1.0 (build 95) and Android 0.9.19, switching accounts without a question

- **Signing in with another account just opens it.** Trekk no longer asks to replace the data on the phone, because Sign Out has already backed it up. The first account's data leaves the phone and comes back when that person signs in again.
- **It asks only when something would be lost:** when changes on the phone never reached the account they belong to. It says how many, and Cancel keeps them.
- **Android keeps which bank app belongs to which account.** That is only stored on the phone, and switching accounts used to forget it, so bank alerts stopped being logged after switching back. Each person's links now wait for them.
- Tests: accounts, sync and profile on the iPhone; on the Android emulator the storage tests and the whole flow against the live server, also with the connection cut.

### 1.0 (build 94) and Android 0.9.18, Sign Out

- **Sign Out** is at the bottom of Profile and in Backup & Sync, where it replaces Log Out. It asks first.
- **Everything is backed up before you leave.** Trekk uploads what is still waiting. If something can't go up, for example without a connection, it says how many changes that is and you stay signed in, unless you choose Sign Out Anyway. Those changes stay on the phone and go up when you sign in there again.
- **Then the login page opens**, and Trekk stays closed after a restart too. The data stays on the phone behind that page. Signing in again as the same person shows it at once and brings the rest from the account.
- **Nobody else sees it.** Another person has to confirm Replace, which removes the data from the phone first, along with forms that were left open. "Continue without an account" does the same and starts empty. While signed out there are no reminders or budget warnings, and Android's widget hides its amounts. Payments from bank alerts are still logged and wait for the next sign-in.
- An expired login doesn't close Trekk: it only asks to log in again, as before.
- No stored records changed. Tests: 7 new tests on the iPhone and the older ones for sync, profile and budgets; on the Android emulator the same rules against the live server with a throwaway account, also with the connection cut, where all 22 payments came back; and the pages by hand on both.

### 1.0 (build 93) and Android 0.9.17, one username per person

- **Nobody else can have your username.** The server keeps the names and refuses one that is taken, also with other capitals. A name is 3 to 20 letters A to Z, numbers, dots or underscores. Names people already had were reserved, if they fit.
- **Sign up with a username and a password**, without Google, on the welcome page and in Backup & Sync. There is no email then, so a forgotten password can't be reset. It can only be changed on a phone that is still logged in. Trekk says so.
- **Log in with your username or your email**, once the account has a password.
- **After a Google login without a username, Trekk asks for one**, once. It can be skipped and changed later in Profile. A name typed before logging in is reserved at login; if someone else has it, Trekk asks for another.
- **Home greets the username first**, then the Google name, then a name from the email.
- **Fixed on the iPhone: "Replace" did nothing** when another person logged in on a phone that held someone's data. The question forgot the login as it closed.
- Guessing is slowed down: 10 logins per name and 10 new accounts per 15 minutes from one place.
- New on the server: the tables `usernames` and `login_attempts`, and the function `username`. Records on the phones kept their form. Tests: the rules in the database (rolled back), 24 checks of the function and several people asking for one name at the same moment on the live project with throwaway accounts (deleted), 7 new iPhone tests and the older login and sync tests, the whole flow on the Android emulator against the live server, and every page by hand on both. Not tried: a real Google login on a phone without a username.

### 1.0 (build 92) and Android 0.9.16, your name on Home

- **Home greets you by name.** The heading "Home" is now the name on the Google login, else the username from Profile, else a name made from the email. With none of them it still says Home. It is smaller than the old heading and stays on one line; a long name ends in "…".
- On a phone that was already logged in, the Google name arrives when the login refreshes, within about an hour. Until then the username shows.
- No stored records changed. Not tested, at the user's request: only built and installed.

### 1.0 (build 91) and Android 0.9.15, filters for Transactions

- **A filter button beside the calendar.** Choose any mix of types, accounts, categories, "No category", a lowest and highest amount, dates and an order. The page counts the matches while you choose. It used to be hidden in the "…" menu and took one of each only.
- **What is on is always visible.** Each filter is a chip under the search field. Its × removes that one, and the round × at the end removes everything.
- **Dates in one tap.** This week, This month, Last month, Last 90 days, This year or your own. The dates now stay when their card is closed; before, closing it dropped them.
- **Everything follows the filters.** The list, the ring, the calendar and a new line in the card with the number of payments and the income and transfers among them. With only income chosen the ring shows income. A transfer is one payment, also when both its accounts are chosen, and never counts as spending or income.
- **Tap a category in the ring** to see its payments.
- **Sort by highest or lowest amount**, next to newest and oldest.
- Saved filters keep all of this, and "This month" in one stays the current month. Filters saved earlier still work, and they sync as before. An older version of Trekk shows the new ones without the parts it doesn't know.
- No stored data changed its form. Tests: 10 new tests of the rules on the iPhone and 8 on Android with the same made-up payments, one that both apps write the same saved filter, a UI test of the whole flow on the iPhone, and the older tests that touch the page. All 89 Android unit tests passed. The Android page was tried by hand on the emulator. Not tried: VoiceOver, TalkBack, and the feel on the real phones.

### 1.0 (build 90) and Android 0.9.14, calmer edges and a tidier More page

- **iPhone: the date filter moves properly.** The ring and the period under "Spending by Category" jumped ahead of their card, and the dates slid across the page title. Now the card slides in one piece and uncovers the dates.
- **More is grouped.** Related settings share one card under a small title: Preferences, Money, Logging, Planning, People, Insights, Backup & Import. Every page is still there. The CSV row has an icon again on the iPhone.
- **A soft edge under the status bar.** What scrolls away there blurs and fades instead of being cut off. On the iPhone the line under the title bars is gone too.
- No stored data changed. Tests: on the iPhone the UI tests for the date filter, for every page in More and for both appearances; on Android every row of More was opened on the emulator, and scrolling took almost the same work per frame as without the blur (1.6 ms against 1.4). Not tried: the feel on the real phones.

### 1.0 (build 89) and Android 0.9.13, a cleaner Review and news of what was logged

- **Promotions and notices stay out of Review.** Trekk now tells them from payments by rules made from the alerts that had collected there. An alert that says money moved always goes to Review. Promotions that mention an amount can be seen for 30 days under Review Inbox → Filtered alerts and brought back. Those already waiting in Review are put away when Trekk opens.
- **Trekk learns from you.** Alerts like one you dismiss stay out of Review, and alerts like one you bring back stay in. It happens on the phone, and what one phone learned reaches the other through Backup & Sync.
- **"Logged 2 new transactions" above the tab bar.** It shows after opening Trekk when payments were logged by themselves. Review lists them. It leaves after 8 seconds or with a swipe down.
- **iPhone: the dots move the cards.** A dot further away used to change the card at once, without any movement. Now the deck goes through the cards in between, as on Android. Swiping by hand is as before.
- **iPhone: readable balances in the accounts list.** The balance was drawn smaller than the account's name. With large text the amounts now sit under the name.
- **Add and edit account:** the explanations under the logos and under Count in Net Worth are gone, on both apps.
- No stored data changed its form. Tests: iPhone 306 unit tests (3 more need the live server and were skipped) and all twelve UI test classes, Android 81 unit tests and the emulator tests that don't need a login. All passed. Filtered alerts was tried on both simulators. Not looked at: the account form without the two texts.

### Android 0.9.12, light card swipes

- **The account cards no longer lag.** The phone now gets the optimised app, and no card is built or rebuilt while the deck moves. The slowest frame of a swipe or dot tap took 18 to 33 ms of work on the emulator, and now 1 to 3.5 ms.
- **A dot further away moves through all the cards.** Before, only the dot beside the current one was animated.
- **Cards glide to their place.** They used to stop about 10 pixels early and jump the rest.
- The cards' look, size and spring are the same. No stored data changed. The iPhone didn't change.
- Tests: 73 unit tests and 47 on the emulator passed. On the optimised app, swipes, dots, taps, screen reader labels and a made-up bank alert were checked. Not tried: the feel on the real phone.

### 1.0 (build 88), Trekk renews itself

- **The Mac renews Trekk on the iPhone by itself.** Every hour, and when it wakes up, it checks how long the signing lasts. From 3 days before the end it asks Apple for 7 new days and installs over Wi-Fi, once the iPhone is unlocked and on the same network. The whole renewal ran once from the background job and installed this build. `./install-iphone.sh schedule` switches this on.
- The reminder on the day before now says what to do when that didn't happen.
- iPhone only. Android didn't change.
- Tests: 296 unit tests (3 more need the live server and were skipped) and one UI test class passed; only the reminder's text changed in the app since build 87, where all twelve passed.

### 1.0 (build 87), a reminder to renew Trekk

- **A notification at 9:00 on the day before Trekk stops opening.** Apps signed with a free Apple account last 7 days. Trekk reads its own end date, so the reminder moves when the app is renewed.
- **The blank logo in notifications** isn't in the app: iOS kept the picture from before build 78. Restarting the iPhone brings the logo. Reproduced and fixed that way on the simulator.
- iPhone only. Android's notifications already show the logo (checked on the emulator), so Android didn't change.
- Tests: 296 unit tests (3 more need the live server and were skipped) and all twelve UI test classes passed on the optimised build. iOS accepted the planned reminder on the simulator. Not tried: the reminder arriving on the phone.

### 1.0 (build 86), the trend line glides

- **Spending Trend:** the line, its dot and the text glide with the finger in one piece, as on Android. Before, they moved in whole pixels and trembled with the finger, and every touch rebuilt the whole Home page.
- `install-iphone.sh` now installs the optimised (Release) build. Signing and data are the same.
- iPhone only. Android didn't change.
- Tests: 294 unit tests (3 more need the live server and were skipped) and all twelve UI test classes passed on the optimised build. The movement was measured in recordings before and after. Not tried: 120 frames a second and the feel on the phone itself.

### 1.0 (build 85) and Android 0.9.11, clearer account settings

- In the account form, "Type" is **Provider** again and "Bank or e-wallet" is **Logo**. Only the names changed: accounts, logging and stored data stay the same.
- Tests: iPhone 292 unit tests (3 more need the live server and were skipped) and all twelve UI test classes, Android 72 unit tests and 47 on the emulator, all passed.

### 1.0 (build 84) and Android 0.9.10, a smaller card slider

- **Small dots** under the cards instead of the big capsule. The page below moves up by about 30 points.
- **Expense, Income and Transfer buttons** above the cards are gone. The + in the tab bar adds all three.
- **Nothing sits behind the last card.** The deck no longer starts over after Manage cards.
- A tap on a dot always goes to that dot's card. Before, some taps chose the one beside it.
- The cards' animation and size didn't change. No stored data changed.
- Tests: iPhone 292 unit tests (3 more need the live server and were skipped) and all twelve UI test classes, Android 72 unit tests and 47 on the emulator, all passed. The swipe was recorded before and after on both and compared. Not tried: the real phones.

### 1.0 (build 83) and Android 0.9.9, account cards with logos

- **New account cards** with the bank's logo, a coloured glow, the balance, and this month's income and spending. The eye hides the amounts.
- **41 logos** of Malaysian banks, e-wallets and savings institutions, 12 card designs and 9 icons to choose from. The choice syncs between phones.
- **Home** has Expense, Income and Transfer buttons above the cards, and a last page, Manage cards, with the total of the available money.
- **Accounts** opens as a wallet: cards fan out, a tapped card opens with its actions and latest payments, and holding a card moves it. There is also a list, and sorting by name or balance.
- **The editor** shows the card while it changes. A new account can take its opening balance from another account.
- **Spending Trend:** the line, its dot and the text follow the finger instead of jumping from day to day.
- iPhone animations can run at 120 frames a second on phones that support it.
- No stored data needs converting. Older versions ignore the new choices.
- Tests: iPhone 291 unit tests (3 more need the live server and were skipped) and all twelve UI test classes, Android 70 unit tests and 47 on the emulator, all passed. Movement was recorded on simulators. Not tried: the real phones, VoiceOver and TalkBack.

### 1.0 (build 82), account cards move like Android's

- **Swiping back** brings the previous card in from the left over the stack, and the current card sinks back. Before, the current card was pushed off to the right.
- A leaving card keeps its tilt, and the cards settle on Android's spring.
- A card caught while it moves stays exactly under the finger.
- The dots under the cards also move when a card further away is chosen.
- iPhone only. Android didn't change.
- Tests: 281 unit tests (3 more need the live server and were skipped) and all eleven UI test classes passed, and the movement was recorded on the simulator and compared with a recording of Android. Not measured: how smooth it is on the phone itself.

### 1.0 (build 81) and Android 0.9.8, loans in one place

- **Loans & BNPL moved from Goals to Bills & Debt → Debt.** It replaces the PayLater accounts and Purchases lists, which showed the same plans again.
- Providers with nothing owed stay in the card, below the others. Fully paid and cancelled plans are under Finished plans.
- A plan's page has Provider settings: due date, limits and reminders.
- Goals now holds subscriptions, budgets and savings.
- No stored data changed.
- Tests: iPhone 279 unit tests (3 more need the live server and were skipped) and all eleven UI test classes, Android 63 unit tests and 47 on the emulator, all passed. Not tried: the real phones.

### 1.0 (build 80) and Android 0.9.7, one Bills & Debt page

- **Bills and Bills & Debt are one page.** Home shows one card instead of two, with what is left this month and the debt with its next bill. A switch at the top changes between Bills (the monthly checklist) and Debt (everything that was on the old Bills & Debt page). More opens the same page.
- The chosen month stays while looking at Debt.
- Nothing was removed and no stored data changed.
- Tests: iPhone 279 unit tests (3 more need the live server and were skipped) and all eleven UI test classes, Android 63 unit tests and 47 on the emulator, all passed. On the emulator, paying an instalment and undoing it changed the debt by that amount and back. Not tried: the real phones.

### Android 0.9.6, the back swipe

- **A page slides off in one piece when you swipe back.** It used to shrink with rounded corners, so strips of the page below showed around it. The page below is now dimmed until it is back in place.
- Forms slide down. A swipe that is called off puts the page back, as before.
- Tests: 63 unit tests and 47 on the emulator, all passed. Swipes from both sides, cancelled and finished, on a page, a form and two pages deep were checked on the emulator, in Dark and Light. Not tried: the real phone.

### Android 0.9.5, the trend chart moves

- **Spending Trend glides between Week, Month and Year**, with the same spring as on the iPhone. It used to jump. The selected letter, the dates under the title and the "No spending" message fade.
- Tapping another range while it still moves carries on from there.
- Tests: 63 unit tests and 47 on the emulator, all passed. Every switch was recorded on the emulator in Dark, and most in Light, with about 60 pictures a second. Not tried: the real phone.

### 1.0 (build 79) and Android 0.9.4, details stay as the user left them

- **A removed merchant stays removed.** The row's title is only the note and merchant that are filled in. It used to add " - Food", the category, when there was no merchant. The category is the title only when there is neither.
- **Suggestions while typing a merchant or note.** Up to five earlier ones, from the same kind of transaction. A tap fills in that field and nothing else.
- **Number fields take only numbers.** Letters are ignored, also from a paste or a full keyboard: amounts, rates, percentages and instalments already paid.
- Tests: iPhone 282 unit tests and all eleven UI test classes, Android 63 unit tests and 47 on the emulator, all passed. Not tried: the real phones.

### 1.0 (build 78) and Android 0.9.3, the logo

- **Trekk has its logo.** The iPhone app had no icon before.
- **iPhone:** one Icon Composer file with every home-screen style: black on white (Default), white on black (Dark), Clear and Tinted, light and dark. It is also on the welcome page.
- **Android:** the same logo as the launcher icon, with a one-colour version for themed icons, in notifications, on the lock screen and on the welcome page.
- Checked: all six iPhone styles in Apple's icon renderer, the home screen in the simulator, and the app drawer and a notification on the emulator. All 279 iPhone unit tests and Android's unit tests passed. Not checked: the styles on the real iPhone, and themed icons on the Xiaomi.

### 1.0 (build 77) and Android 0.9.2, smoother movement

The look is unchanged. Reviewed with the `apple-design` skill.

- **Account cards (both).** A moving card can be caught and swiped again, so two quick swipes move two cards. Flicking back after a long pull stays on the card. Very short flicks count on Android.
- **Press feedback (iPhone).** Buttons, cards and rows shrink and dim slightly as soon as they are touched. Android already had its ripple.
- **Pages (Android).** Pages settle on springs, and a back swipe that is called off glides back instead of jumping.
- **Arranging accounts (Android).** Rows glide to their place.
- **Bills (both).** The phone vibrates once when a bill is marked paid.
- **Reduce Motion (iPhone).** The date filter fades, and the W / M / Y switch changes at once.
- **Large titles (Android)** have slightly tighter letters, as on the iPhone.
- Tests: iPhone 279 unit tests and all ten UI test classes (after the last swipe fix, only the card one again); Android unit tests, 36 emulator tests and scripted swipes. How it feels on a real phone, and the vibration, can't be tested that way.

### Android 0.9.1, swiping back through the cards

- **Home's cards swipe both ways again on Android.** The gesture kept thinking the first card was in front, so swiping right never went back. The iPhone never had this.
- Swiping left past the last card no longer jumps to the first by accident. It pulls and springs back, as on the iPhone.
- Tests: Android unit tests, and swiping both ways through five cards on the emulator.

### 1.0 (build 76) and Android 0.9, planning, people, reports and card order

- **Home shows only the account cards.** The All Accounts card is gone. More → Accounts sets the order by dragging.
- **Planning:** budgets of any length with alerts, goal deadlines and automatic saving, bills with a changing amount or an end date, any repeat cycle, repeating transfers, reminders, a money plan.
- **People:** Who Owes Who, Bill Split and Trips.
- **Entry:** templates, a payment typed as a sentence, subcategories, item lines and prices, statement import, duplicate.
- **Overview:** reports with CSV and PDF, a monthly report with a health score, net worth, a calendar and saved filters.
- **App Lock** on both, and a home-screen widget on Android.
- **Fixed:** ticking an instalment offers the payment the bank alert already logged. Running-balance bills can be edited. Setting a balance is exact even when another phone's clock is ahead. One repeating item without its account no longer stops the others.
- New Supabase table `items`, and an `extra` column on seven tables.
- Tests: iPhone 277 unit tests and all UI tests, Android 59 unit tests and 47 on the emulator, all passed. Updating from build 75 and Android 0.8 kept every record on the simulator and the emulator. Not tried: real bank statements, sharing a report, the widget on a real phone.

### 1.0 (build 75) and Android 0.8, declined payments and fuel holds

- **Declined Apple Pay payments aren't counted** (iPhone). Wallet's "Declined" notification removes the tap that was logged. Wallet must be added to the notification automation.
- **Setel fuel shows the final price** instead of the amount on hold. Setel must be added to the iPhone's automation.
- A payment the bank confirmed is never removed by a late "Declined" notification.
- Tests: iPhone 221 unit tests (only the old opening-balance one fails), Android 42 unit tests and 22 on the emulator.

### 1.0 (build 74) and Android 0.7, AEON Bank

- **AEON Bank is read**, from real alerts: DuitNow transfers received, and payments.
- AEON's payment alert doesn't say who was paid. It becomes a transfer when the same amount reaches another of the user's accounts within 10 minutes, unless that money came from somebody else. Otherwise it is an expense.
- AEON alerts already waiting in Review are paired by the same rule.
- Tests: iPhone 214 unit tests (only the old opening-balance one fails), Android 38 unit tests and 21 on the emulator.

### 1.0 (build 73) and Android 0.6, tidier transaction rows

- Transfers are named after the accounts ("Touch N Go → Aeon Bank") instead of the user's own name. A note on a transfer shows before the date.
- Every row is two lines; the time no longer wraps onto a third.
- Amounts have their own column, so they line up and titles stop before them.
- Tests: iPhone 213 unit tests (only the old opening-balance one fails), Android 37 unit tests and 21 on the emulator. Rows checked with very long names and large amounts on both.

### 1.0 (build 72) and Android 0.5, transfers between Maybank and Touch 'n Go

- **Maybank is read**, from real alerts: money received, and Scan & Pay. So is Touch 'n Go's "You just got paid".
- **A QR payment to your own name is a transfer** when the money arrives in another of your accounts. QR payments to shops stay spending.
- **A bank app that isn't linked is no longer silent (Android).** Trekk says so when it sends a payment alert, with a Link button that also logs the alert that was missed.
- **Notifications** say "Saved as a transfer ✓ RM 1.00" with both accounts, and on Android show on top of the screen. "Needs review" is replaced once the other half arrives from another phone.
- Alerts waiting in Review are read with new formats too when the other bank's alert is there.
- Tests: iPhone 213 unit tests (only the old opening-balance one fails), Android 37 unit tests and 21 on the emulator. On the Xiaomi, real Maybank → Touch 'n Go and Touch 'n Go → Maybank alerts became transfers.

### 1.0 (build 71) and Android 0.4, CSV import uses the account you already have

- A bank's plain name in the file ("Ryt Bank") now goes into the only account at that bank ("RYT") instead of making a second one. The preview shows where it goes. Two accounts at the bank, or a name such as "Ryt Savings", still make a new account.
- Imported payments dated before the balance was last set no longer change it.
- **`install-iphone.sh`** builds and installs on Amvx over Wi-Fi, also when the router drops the announcement Xcode finds the phone by.
- Tests: a new CSV one on each app. iPhone 210 unit tests (only the old opening-balance one fails), Android 34 unit tests and 20 on the emulator. Build 71 was installed on Amvx over Wi-Fi with all records kept. The CSV import itself was not tried on a phone.

### 1.0 (build 70) and Android 0.4, sign-in page, profile, transfers across phones, local AI on Android

- **Welcome page.** A phone with nothing in Trekk asks once: sign in, create an account, or continue without one. Phones already in use never see it.
- **Profile** in More: username, picture, and creating or changing a password for email login. New Supabase table `profiles`; Email login switched on.
- **Transfers across phones.** When one phone logs one bank and another phone gets the other bank's alert, the two become one transfer. This now also works when Trekk can't read one bank's wording: same amount, opposite direction, two own accounts, 10 minutes, and only one possible match. Bank Islam and AEON Bank are new account types.
- **Phone clocks that differ.** When the other phone's clock ran slightly ahead, the cloud dropped pairings and account merges. Changes are now always newer than the row they change.
- **Local AI on Android** (Gemini Nano). It sorts shops that history and the word lists don't know, reads unknown bank alerts and fills them in for the user to confirm, and words the insights. It never confirms a payment itself. On 58 made-up shop names: 34 right, 1 wrong, 23 left in Other.
- **`Android/install.sh`** builds and installs on the phone over Wi-Fi.
- Tests: iPhone 209 unit tests (only the old opening-balance one fails), Android 34 unit tests and 19 on the emulator, plus both apps against the real server with a throwaway account: the balances matched on both. Android 0.4 is installed on the Xiaomi 15T with all records kept, the last time over Wi-Fi. Build 70 is installed on Amvx over build 69: all records kept, and an account and a category made on the Xiaomi arrived on their own. Not tried: real alerts from Maybank, Bank Islam or AEON Bank, and a transfer between the two real phones.

### Android 0.3, the same app as on iPhone

- Every iPhone screen and feature, with Android's own back gesture, dialogs, pickers and permissions: Home cards, trend and bills, Transactions with search, date range and donut, Goals, subscriptions, Bills, recurring items, Loans & BNPL, Bills & Debt with forecast, affordability and insights, reminders, CSV, receipt scan, Review Inbox, custom categories, balance changes, Dark and Light.
- Not on Android: the Apple Pay trigger, on-device AI categories and AI wording of insights.
- Sync now covers every record type. Upgrading from 0.2 keeps the data and downloads everything again once.
- Receipt text uses ML Kit on the phone, with its usage reporting removed. The app is arm64 only and needs Android 10.
- 27 unit tests and 13 database tests passed, lint has no errors, and the screens were checked on the emulator with made-up data. Installed on the Xiaomi 15T over 0.2: it opened and kept its records; shipped after the user confirmed by asking to push. Not tried at ship time: Google login on Android, the new record types against the real Supabase project, real bank alerts.

### 1.0 (build 69) and Android 0.2, optional Google login with backup and sync

- More → Backup & Sync. Logging in copies everything to the user's Supabase account and keeps all their phones the same. Without a login nothing changes and nothing is sent.
- Works offline, merges data from two phones, counts one payment logged by two phones once, asks before another person's login replaces a phone's data, and can delete the account with all cloud data.
- Android 0.2 also counts balances set on iPhone correctly and keeps subscription and plan payments read-only.
- Tested with made-up data against the real Supabase project: all record types restored identically on a second phone, iPhone and Android read each other's data with equal balances, a payment logged on Android with Trekk closed was uploaded, and account deletion left nothing behind. Upgrading from build 68 and Android 0.1 kept all data. Built and installed on Amvx; shipped after the user confirmed by asking to push. Not tried at ship time: a real Google login, a real Android phone, real bank alerts.
- 23 December 2026, no new build: Google login switched on in Supabase. Login and first sync worked on Amvx. Android 0.2 installed on the user's Xiaomi 15T, the first real Android phone.

### Android 0.1, payment detection

- New Kotlin app in `Android/`. It reads notifications from the bank apps the user links, logs payments, pairs transfers between own accounts, suggests categories and sends unknown payment alerts to Review. It has no internet permission.
- 10 unit tests passed. On the Android 17 emulator, made-up alerts were logged once each with the screen off, after a force-kill, after a reboot and after notification access was turned off and on. Merged at the user's request before any test on a real phone or with real bank alerts.

### 1.0 (build 68), OTP filter no longer drops real payments

- The filter looked for "tac" anywhere, so "TACO BELL" and "contact us" counted as verification codes and the payment was silently discarded. "otp" and "tac" now only match when no letter follows.
- Compiled for iOS and the filter was checked on its own with made-up text. Merged at the user's request before it was installed (phone unreachable); unit tests not run.

### 1.0 (build 67), Short shop names

- Automatic logs save the shop's main name. About 100 known spellings of common chains map to the usual name without the branch ("7-ELEVEN MALAYSIA SDN BHD" is 7E, "MIXUE TEST" is Mixue). Other names lose "(M) SDN BHD", "BERHAD" and anything after it. Typed names and older rows are unchanged, and category history still matches across long and short names.
- Names that look like a person's (common Chinese surnames and Malay first names, as well as BIN, BINTI, A/L and A/P) stay in Other instead of going to the on-device model. The model must now also say the name is a known brand or states what it sells; otherwise the row stays in Other.
- Built and installed on Amvx; shipped after the user confirmed by asking to push. The standalone check of the rules passed and the test target compiles; the unit tests were not run.

### 1.0 (build 66), Categories from shop names

- `CategoryRules` has about 600 keywords: generic words plus well-known Malaysian and global chains (fast food, coffee, convenience stores, supermarkets, petrol stations, rides and transit, bills, shopping, entertainment, health, subscriptions, and Travel/Education when those categories exist). The longest matching keyword wins, so "Uber Eats" is Food and "Uber" is Transport.
- `AICategorizer` fills in categories after an expense is saved, right after each Shortcuts log and when Trekk opens: merchant history and the chain list first, then the on-device model choosing one of the user's categories. It only changes untouched bank-alert and Apple Pay expenses with no category or the automatic Other, skips personal names, and marks its picks Auto. Rows logged before this build are filled in the same way.
- Built and installed on Amvx; shipped after the user confirmed by asking to push. A standalone check of 46 merchant cases passed and the test target compiles; the 4 new unit tests were not run.


### 1.0 (build 65), BNPL counts as spending only when paid

- Adding a plan put its whole total into Transactions and spending on the day it was added (Recent Activity showed the full RM amount even with instalments already paid). Now adding a plan records nothing except a down payment. Each instalment payment (Pay, a tick in Bills, an automatic payment, Settle in full) is an expense from the paying account in the plan's category, so it counts once, when paid. A payment for a whole bill is split into one expense per plan. Instalments already paid and reminder-only ticks create nothing.
- Refunds, cancellations and fee corrections now only change what is owed. Deleting a plan keeps its payments and down payment in Transactions.
- Shipped after the user confirmed on the phone.
- A one-time migration on launch removes the whole-plan expenses and adjustment records from builds 60–64, and turns transfer repayments into plan expenses.
- 159 unit tests ran; only the existing `openingBalanceChangeSetsTheBalanceExactlyAndKeepsHistory` failure. New tests cover spending, split bill payments and the migration. The Loans & BNPL and form-draft UI tests passed on a clean simulator.

### 1.0 (build 64), Loans & BNPL form keeps what you typed

- Leaving the app with the Loans & BNPL sheet open reset every field: iOS re-created the sheet on return. The form now keeps a draft on the device as you type (per plan when editing) and restores it, including after iOS ends the app. Add, Save and Cancel clear it.
- New `LoanFormDraftUITests` (leave and return, relaunch, Cancel) and the Loans & BNPL flow passed on a clean simulator. Built and installed on Amvx.

### 1.0 (build 63), Loans & BNPL add sheet, Compare rates and running balances

- One Loans & BNPL sheet with an Instalment plan / Running balance switch, opened from the Goals card. Providers are chips with neutral initial badges (SPayLater, TikTok PayLater, Atome, Grab PayLater, Lazada PayLater, Boost PayFlex, Other lender). The provider's account is created the first time it is used.
- Instalment plan: amount financed hero, Compare rates (ranks providers with a sourced rule by total cost; others are listed as "Rate not sourced"), tenure tiles with 0% marks and a Custom tile, a one-line default-rate summary with Change rate / Use default, monthly and first payment side by side, instalments already paid, first payment date, purchase details, Track in Bills and a cover image.
- Running balance (postpaid): bill amount, due date, paid from, and When I tick it / Reminder only. Each month's bill is added from the provider screen ("Add this month's bill"). It counts as spending when added.
- Provider and plan screens use a charcoal hero card, a badge and name header, and solid bottom bars. The plan detail order matches the reference: outstanding, grid, Settle in full, payment history, late-charge warning, how it works. Bills rows show the provider badge.
- Shipped after the user confirmed on the phone.
- Fixes found in review: a failed plan save no longer leaves an empty provider account behind; moving a plan to another provider moves its payments; running balances stay on Goals between bills; the add sheet can't be swiped closed after typing; the provider settings form keeps the running-balance flag and image.
- 7 new repository tests passed (157 unit tests in total; only the existing `openingBalanceChangeSetsTheBalanceExactlyAndKeepsHistory` failure). The Loans & BNPL UI flow passed on a clean simulator, and its screenshots were reviewed in Dark and Light.

### 1.0 (build 62), Calendar instead of steppers

- PayLater provider settings use a calendar for the next payment due date, repeated monthly. TikTok keeps its two published cycles as chips. The reminder timing, other plan length and tenure in the affordability check use menus or chips. Instalments already paid is a number field with "of n".
- Built and installed on Amvx. No tests ran.

### 1.0 (build 61), Loans & BNPL structure

- Goals has a Loans & BNPL card showing the total left, a debt-service ratio, an optional monthly repayment budget, and an add menu for a loan or instalment plan or a postpaid plan. Rows are grouped by provider ("2 plans · due 21 Dec"), or show a single plan's "1 of 12 paid", with the amount owed and the monthly amount.
- The provider screen shows what is due this month and each plan in that bill with a progress bar and the total left. A Pay button records the payment.
- The plan detail shows the outstanding amount with instalments paid, a grid (monthly with the last instalment, total payable, financed, next due), Settle in full (records the lender's quote, with a rebate or fee correction for any difference), the plan's payment history, the provider's late-charge warning, how it works and the charges, and buttons to delete the plan or open the Bills checklist.
- Plan form: price summary, provider chips (adds Atome, Grab PayLater and Lazada PayLater with no invented rates), a Paid from account, tenure chips with 0% marks from sourced rules, charge types (0% / %/mo / %/yr / reducing balance in Decimal), monthly and first payments worked out by Trekk and editable, the lender's total, a different amount each month, instalments already paid (no past transactions), first payment date, Track monthly in Bills with Automatically / When I tick it / Reminder only, and a cover image.
- The Bills checklist and the Home Bills card include tracked plan instalments. Ticking one records a payment for that instalment. Automatic plans record on the due day. Reminder only marks the instalment paid without a transaction. PayLater cards on Home show what is owed.
- Built and installed on Amvx. No tests were run for build 61 (as requested).

### 1.0 (build 60), Bills & Debt (PayLater)

- More → Bills & Debt and a Home card track SPayLater, TikTok PayLater and other PayLater accounts with credit and available limits (labelled as entered by the user, with the time they were last updated), billing cycles and reminders.
- Purchases record the item, merchant, price, discount, down payment, tenure, fees, tax and schedule. You can enter the exact instalments, a confirmed total, or an estimate from a versioned provider rule or a custom rate. Detail shows the original price, fees, total repayment, extra cost, paid, remaining and next payment. Refunds, cancellations, fee corrections and early payments are supported. Edits keep instalments already billed and never change recorded payments.
- Instalments combine into monthly bills per account (upcoming, due today, partially paid, paid, paid late, overdue). Payments are transfers from a chosen account, so they are never counted as spending again. You can edit or reverse them from the bill's payment history. Possible late charges stay as warnings until confirmed.
- Debt summary with amounts due in 7, 30 and 90 days, monthly commitments and a 90-day cash forecast with a buffer and essential spending. The affordability check gives one of four verdicts and explains the numbers behind it. Deterministic spending insights come with optional on-device AI wording.
- 15 new unit tests and the new PayLater UI test passed on the "Trekk UITest" simulator. In the full unit run (150 tests), only `openingBalanceChangeSetsTheBalanceExactlyAndKeepsHistory` failed, and it fails on unchanged `main` too. Built and installed on Amvx; phone verification pending.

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
