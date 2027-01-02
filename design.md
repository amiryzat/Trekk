# Premium iOS Expense Tracker

## Objective

Design an original iPhone dashboard that pairs minimalist digital banking aesthetics with frosted glass, warm orange gradients, and subtle ambient lighting.

- **Reference 1** informs the bank card material, reflective borders, dimensional lighting, smooth gradients, and illuminated edges.
- **Reference 2** informs the dark dashboard, orange accents, financial data visualisation, transaction list, and minimalist components.

Use both references as visual inspiration and create an original layout.

The Android app uses the same colours, cards and layout (`Android/app/src/main/java/com/amiryzat/trekk/ui/Theme.kt`), with Roboto, shared Trekk icons and Android's own dialogs, pickers and back gesture. Both apps use the same bundled Tabler vectors for app-owned icons, with stored category and account icon choices mapped through the [icon registry](icons/README.md).

**Sign-in page and Profile (both apps).** The logo made of white dashes that gather and drift (black in Light), and a large centred title with nothing under it. Below: Email or username, Password, "Forgot password?" on the right, the orange Sign In button, a hairline with "or continue with", Google's own logo in a 60 pt square with 18 pt corners, and "Don't have an account? Sign up" with the last words in orange. While the keyboard is open the logo, the hairline and Google make room. A field has its name above it in small grey text, a filled box 56 pt high with 16 pt corners and an example inside, and no icon. The button has the same shape, stands right under the fields and is dimmed until they are filled in. Sign up is one thing per page (email, password, username), with the title on the left and a three-part bar, 4 pt high and orange, beside the back arrow; the code page belongs to the first part. A mistake stands on the left right under its field, in red, and the field gets a thin red border until something is typed.

After a login the page fades, and the logo moves to the exact middle of the screen, 80% of its width and 320 pt at most, where it hovers by 7 pt. It leaves by a step back to 90%, then grows to 18 times its size in 0.75 s while Home settles from 106%. No words. With Reduce Motion it stands still and fades.

The code page is centred: an envelope in a 72 pt tile, "Check your inbox", where the code went, the boxes, and "Didn't get it? Resend in 0:25". The boxes lie in a capsule 60 pt high; the first and last follow its round ends. An orange ring springs from box to box while digits rise in with a blur. Full, the boxes flow together into a pill that says Verifying. Right: it turns green and says Verified, for about 1.5 s. Wrong: it opens again as red boxes, a little too wide at first, the digits drop out from the last to the first, and the ring is back at the start. With Reduce Motion only the end states show.

Pages slide sideways in 0.42 s while the button glides to its new place. The code page has none, because full boxes check themselves. A mistake keeps the keyboard open, except when the way on is Google's button, which the keyboard would hide. No paragraphs, hints or reassurances on these pages: only a mistake gets a sentence. Password fields end with an eye in a 44 pt touch area. After Sign Out the same page returns as "Welcome back". Profile is the first card in More: the picture, or the first letter of the username, or a person icon. Profile uses the grouped cards of More, with Verify in apricot at the end of an email that isn't verified (it opens the code page). Home's avatar shows the same picture.

**Delete Account and Sign Out** stand side by side at the end of Profile, the same size and 16 pt apart. Delete Account is on the left in grey, Sign Out on the right in orange on a faint orange. Only the question that follows shows Delete in red.

## 1. Visual Identity and Colour Palette

| Role | Value |
| --- | --- |
| Background | `#181818` (Light `#F5F5F5`) |
| Card surface | `#242424` (Light `#FFFFFF`) |
| Elevated surface | `#303030` (Light `#EDEDED`) |
| Primary accent | `#F2935F` (Light `#CF5828`) |
| Main button | `#F4B28A` (Light `#F4AB80`) with `#171717` on it |
| Chosen | `#F0E2D9` with `#171717` on it (Light `#F2B697` with `#171717` on it) |
| Accent text | `#F2935F` or `#F5B185` (Light `#AA401B`) |
| Icon tile | `#303030` (Light `#F3F3F3`) |
| Burnt orange | `#E87A48` |
| Primary text | `#F5F5F5` (Light `#171717`) |
| Secondary text | `#A6A6A6` (Light `#606060`) |
| Subtle borders | `#3A3A3A` (Light `#DADADA`) |

These are the Trekk Orange defaults. More → Accent colour changes the interactive roles independently of Appearance. Store a preset name or `hue:0` through `hue:359` under the device-local `trekk.accent` key. Unknown settings use Trekk Orange. Preview the other appearance locally. Apply a preset on tap or a custom hue when adjustment ends.

- Keep the OKLCH rules in `Accent.swift` and `Accent.kt` aligned. Decrease chroma until the target tone fits sRGB. Use the explicit defaults for Trekk Orange. Keep backgrounds, glass, borders, ordinary icon tiles and body text neutral.
- Use `amber` and `apricot` for links and navigation, `accentIcon` for icons, `controlAccent` for progress and single-series marks, and `actionFill` with `onAction` for a primary button. Use `choiceBackground` or the shared segmented control for selection. Pair `selected` with `onSelected` for a filled selection. Light uses a deeper fill with white text at increased contrast.
- Use the financial roles for income, outflows, estimates, warnings, deletion and budgets. Include a sign, label, icon or other state cue. Keep paired cash-flow series independent of the accent. Resolve category icons, bars, legends and rings through the saved category colour and `RingMath.onWhite`. Aggregated Other uses slate and Uncategorised uses grey. Preserve original bank, account, provider and photo assets.
- Exercise new pairs in `ThemeTests` and `PaletteTest`, including composite surfaces, both appearances and increased contrast. Target 4.5 to 1 for normal text and 3 to 1 for meaningful marks. See [Apple colour](https://developer.apple.com/design/human-interface-guidelines/color), [Material colour roles](https://m3.material.io/styles/color/roles) and [WCAG 2.2](https://www.w3.org/TR/WCAG22/).

## 2. Overall Design Language

Use neutral charcoal backgrounds, frosted-glass materials, subtle translucent overlays, thin reflective borders, and smooth gradients. Create realistic depth with soft shadows and large rounded corners. Use minimalist iconography, generous spacing, and a clear visual hierarchy to give the app a refined fintech aesthetic.

## 3. Bank Cards

Give the cards a dark translucent upper section, a subtle charcoal-to-burnt-orange gradient, and a diffused glow concentrated along the bottom and edges. Use a thin semi-transparent white border, soft reflective highlights, and a corner radius of about 20–24 pt. Apply subtle background blur and layered transparency where they add depth. The result should evoke the dimensional lighting of a premium physical bank card.

Each card includes the issuer logo, chip illustration, cardholder name, masked number, expiry date, and Visa or Mastercard-style network branding. Let users swipe horizontally between saved cards.

## 4. Dashboard Layout

### Header

Show a greeting such as “Good morning” with the user’s name under it, a notification icon, and the user’s profile avatar on the right. Keep the layout minimal, with comfortable spacing.

### Total Balance

Place a large balance amount under the “Total Balance” label and provide a small visibility toggle. Show the percentage change from the previous month and add a subtle orange glow behind the balance area.

### My Cards

Pair the “My Cards” heading with a “See All” action. Show the selected card prominently in a horizontal carousel, using the layered gradients and lighting described above. The logo is 32 pt/dp on Home and 34 pt/dp in the Accounts stack, expanded card and editor preview. Keep the header centred and the balance dominant, with smaller monthly figures and muted labels in two supporting columns. Accounts List uses compact rows, smaller logos and inset separators.

### Spending Overview

Show what was spent as one large amount. Show the trend as a smooth orange line with a soft glow and a subtle orange gradient fill underneath, and a faint dashed grid. Provide a Week, Month, and Year period selector. The line changes point by point from left to right, inside the chart, and the old labels fade out before the new ones fade in.

### Recent Transactions

Stack transactions vertically in subtle dark-grey containers. Each row includes a category icon in the category's own colour, transaction name, category or merchant, date, and right-aligned amount. Make incoming and outgoing amounts easy to distinguish while keeping the rows visually quiet.

Example transactions include Salary, Groceries, Food & Dining, Transportation, Shopping, and Subscription.

### Bottom Navigation

Use a native-feeling iOS tab bar with five destinations in this order:

1. Home
2. Statistics
3. Add (+)
4. Goals
5. More

Use minimalist outline icons and highlight the selected destination with the primary orange accent.

## 5. Component Styling

| Component | Styling |
| --- | --- |
| Buttons | Rounded corners, white labels, subtle pressed states, and orange gradients for primary actions. |
| Cards | Dark elevated surfaces, subtle borders, consistent padding, and corner radii of 18–24 pt. |
| Charts | Smooth curves, orange gradient area fills, and minimal visual clutter. |
| Icons | Consistent thin-line style with orange for selected or important actions. |
| Typography | SF Pro-style type, large bold financial figures, semibold section headings, and small muted supporting labels. |

## 6. iOS Design Requirements

Design specifically for iPhone. Respect safe areas, use a native-feeling status bar and tab bar, and follow iOS spacing conventions. Keep text readable and use consistent spacing and corner radii. Make the dashboard vertically scrollable and avoid desktop-style layouts.

## 7. Design Constraints

- Keep the interface predominantly black and charcoal, with orange as the signature accent. Avoid blue, purple, green, and unrelated accent colours.
- Reserve the strongest glass treatment for bank cards and selected highlights. Keep ambient glow subtle and avoid neon effects.
- Keep the layout original and prioritise readability and a clear financial hierarchy.

## Final Design Goal

Create an elegant, immersive expense tracker with dimensional frosted-glass bank cards, a minimalist orange-accented dashboard, and an unmistakably native iPhone feel.

## As built (differences from this brief)

The brief above is the original direction. What shipped differs in these ways; `CLAUDE.md` ("UI decisions") has the rules.

- Both appearances use a plain neutral canvas on every page, with no glow or other decorative background (the user, 26 December 2026). Cards are one step lighter with a hairline border. Orange is for the main button, links, switches and charts only; what is chosen is cream, or an accent tint in Light.
- Light pairs warm coral orange controls and chart marks with peach badges and a stronger orange for readable links.
- Shared cards use solid theme surfaces and subtle borders. The native tab bar and navigation controls follow the selected appearance.
- Account cards are near-black with a soft glow in the bottom right corner, in the colour of the bank's logo or of the chosen design, and a thin edge in the same colour. They show the logo, name, kind, balance, and this month's income and spending, and look the same in Dark and Light.
- A card for a bank or e-wallet has a round QR button in its top right corner, in the card's ink at 10%. It turns the card over in its place. The other side has the same design: logo, bank, name, number and small round buttons on the left, the QR centred vertically on a white tile on the right, up to 136 pt or dp wide, with 9% of its width free around it. The shared picture uses the same tile and card designs, without the edge, under a fine grain, in Montserrat. In its place the user's photo can fill it, darkened 45%, with white words, and blurred with a slider. The name is in capitals. Its poster is 4:5 with the tile at 0.62 of the width.
- My Cards is a stack with right-peeking layers. The cards follow horizontal drags and spring into place on release. Only cards that come next peek out, so nothing sits behind the last one. Small bare dots sit close beneath the deck: the active one is a short bar in the text colour, and a plus stands for Manage cards. Choosing a dot further away flips through the cards in between.
- The account cards come first, in the user's order. The total is only on the last page, Manage cards.
- Expanded accounts put Edit card, Transfer, Transactions and More below the card, followed by a compact transaction preview. Transfer appears when another account exists. Destructive menu icons use the destructive colour. The accounts screen is a wallet: cards fan out from one pile, a tapped card springs to the top while the others slide into a pile below, and a held card can be moved. On Android, tapping a Home card opens the wallet with the selected card, details and lower stack positioned from the first frame of the page transition. See All opens the overview in its saved mode, and switching to Cards fans out the overview without opening a card. During the fold, cards draw in deck order so the card returning to its slot slides behind the cards below it. Only a card held for reordering draws above the deck. The stack exposes 64 dp per card at standard text size and grows for larger text. In the editor the glow fades over, the logo pops and one light crosses the card.
- In the accounts list the balance is the strongest figure of a row; this month's income and spending sit small under it.
- After payments were logged, a slim glass bar slides in above the tab bar ("Logged 2 new transactions", Review in orange). It follows a finger down and leaves after 8 seconds.
- Touching a bar chart draws a thin line through the bar, with the day (grey) and the amount right above the line in the title's place. The other bars step back.
- On the trend chart a line, a dot and a short text glide with the finger along the curve, in one piece.
- The logo is one flat shape, black on white in Light and white on black in Dark. Clear, Tinted and Android themed icons recolour the same shape.
- Buttons, cards and rows shrink to 97% and dim while pressed, then spring back. With Reduce Motion they only dim.
- The account cards can be caught while they move, and a swipe goes where the finger was heading. Going back, the previous card slides in over the stack on both apps. Pages on Android settle on springs without bouncing.
- Pages added in build 76 (Net Worth and others) use the same solid canvas, shared cards and rows as the other secondary pages.
- Typography is the system font (SF Pro), not a bundled typeface.
- The tab bar is icon-only: Home, Statistics, Add (+), Goals, More. On iPhone it stays on every page except Transactions, which slides over it. On Android every page covers it, with a round back button and a centred title above.
- A panel at the bottom of Transactions and Statistics chooses the period: swipe sideways between last days, calendar and own dates, pull up for the filters. When the user goes to another tab it slides down behind the tab bar, and it comes up again with its own tab. On Transactions it rises once the page has slid in. It has the card colour, 26 pt top corners and small dots like the account cards.
- A Statistics card grows into its page and shrinks back into its place. Then the charts draw themselves once in 0.9 s: bars one after another, the line from the left, its dot last. Big amounts stand on the left, under their label.
- Numbers that follow a filter, a search or a period roll to their new value in 0.9 s, digit by digit: up when they grow, down when they shrink. What stands beside them glides along. A number in a fixed place, such as the ring's amount or a percent in a column, stays on its line while it rolls.
- A payment that is added, edited or deleted moves the chart, the amounts and the list in one motion of half a second, after its form has gone. With Reduce Motion they change at once.
- The square behind an icon is the same grey for expenses and income. On an account card a minus stands clear of RM.
- Categories have one colour everywhere, on icons and in charts. In their ring the picked part grows and the others fade to 30%, while its name, amount and share stand in the middle. A held finger goes from part to part.
- Budgets share one card with its title and Add. The preview shows up to three budgets in their saved order. When more are available, the first two share a row and the third fills the next row. Show more reveals all budgets in pairs, with any lone tile filling its row. The card expands and collapses smoothly.
- Hold a budget tile and drag it onto another to rearrange the budgets. The others make room while it moves. The order saves when the tile is dropped and follows the account across phones. Budget tiles keep their category symbols. Light budget tiles use subtle status tints on white. The ring, category icon, percentage and status text use sage within budget, amber near the existing warning threshold and rose when over. With zero or negative net spending, the surface stays closer to white. Dark retains its existing neutral tiles. The compact status reads Left, Over or At limit. The budget detail and editor show the full limit.
- On Android lists and cards change with SwiftUI's `.snappy` spring (0.5 s, bounce 0.15): new rows fade in at their place, removed ones fade out where they were, the rest glides and the card's edge with it.
- Home "Recent Activity" is one card with a `View >` link. It opens Transactions like any other page. Transactions shows one card per day with faint inset dividers. Both lists share compact row sizing. Home includes the date in each row subtitle. Income is green.
- An empty page says so in its middle, with an icon and a short title: no explanation and no buttons. Under a card, the message is in the middle of the room below. One page has one button for adding a thing.
- A category is chosen from a page of coloured circles with dark icons and names, four in a row, with a search above. The chosen one has an orange ring. A main category with subcategories opens a second page: "Use Transport" on top, its subcategories below in the same colour, each with its own icon. In a form the chosen one is a 32 pt circle on the right of its name; a payment method's grey icon stands in the same column.
- Payment methods have grey icons without a tile, as large and as far from the word as the category's. On iPhone, shared vectors use 28 pt tab images, 22 pt actions and 23 pt row glyphs inside 40 pt badges. Category tiles use 24 pt glyphs, and budget glyphs take up 40% of the ring. Custom logos and covers fit their preview without losing the sides.
- A row swiped to the left shows Delete: a pale red button with red words, as high as the row, with the corners of the card, and 12 pt away from the amount. The row follows the finger on every frame and comes to rest without a bounce. In a card it stays inside and fades out over the last 18 pt before the edge. After the tap it fades out in 0.12 s and the rows below glide up.
- A row's title shows only the note and merchant the user kept. The category is the title only when both are empty.
- While the merchant or note is being typed, earlier ones appear as chips.
- Transaction rows are always two lines. Transfers are titled with the accounts (`Touch N Go → Aeon Bank`), not a person's name. The amount sits in its own column, at least 80 pt wide, so rows line up.
- Secondary screens, sheets, and add/edit forms use solid theme backgrounds.
- Spending by Category shows the selected period beneath its heading. It defaults to the current month and follows the filters while any is on, with one more line for the number of payments, income and transfers. With only income chosen it is Income by Category; with only transfers just that line stays, on its own card. Opening the filter slides this card down in one piece and uncovers the dates behind it.
- In the open panel the four types are equally wide pills, filled in the colour of chosen things. Below, one box lists Accounts, Categories, Amount, Sort and Saved filters: name on the left, the choice on the right (grey for all, orange when something is chosen) and a small arrow. A row opens in place into two even columns with a logo or icon, the name and an orange tick on a faint orange. Filters that are on are orange text on a card-coloured capsule with an ×, in one row that scrolls sideways under the search field, with a round × for all of them at the end.
- Inside Profile, Sign-in methods shows the rows while the app checks their status. Create Password and Change Password stand on their own. Email codes appear in the flows that use them.
- The profile card leads More with a 68 pt/dp circular avatar, a larger username, wrapping account text and a chevron on the selected accent’s tint. The entire card opens Profile.
- The More page groups related settings into shared cards with a small grey title above each. Rows show the icon badge, title and subtitle, and the lines between them start at the text.
- Content that scrolls under the status bar blurs and fades. There is no hard edge, and the clock stays readable in Dark and Light.
- On iPhone the large Transactions title collapses into the navigation bar. The trailing date follows the day at the top of the list and updates independently of the title.
- The Appearance card in More shows the active mode and has no trailing chevron but a small switch: a moon and a sun change places, and the knob slides over while the pill fades (about 0.4 s). The new appearance expands in a circle from the switch across the screen over 620 ms, easing into and out of the movement. The moon and sun move inside the circle as the rest of the screen changes. With system motion disabled the appearance changes immediately. The choice persists on the device, with Dark as the default.
- Goals starts with a title-case Subscriptions section. Its card shows the monthly MYR total beside the shared Add pill, and each row opens its settings. Loans & BNPL below has the same card: what is owed, Add, up to three plans and a link to Bills & Debt.
- A budget card grows into its page: the budget, Edit Budget and Delete Budget side by side, then its payments by day.
- Informational text below form fields and sections uses the muted caption style. It wraps and follows the system text size.
- What Save misses stands under its field in the error colour, caption size, and the form scrolls there. Under the big centred amount it is centred. A button that still waits for something answers a tap and says what.
- "Use a template" is a row with an icon and a chevron that slides to a page: search, then a card for each template with its category icon, details and amount.
- Forms are cards without lines between their rows, on both phones. What a form is about is a selector above the cards. An account is chosen from chips with each bank's logo. All cards stand 22 pt apart. Editable forms use native keyboard avoidance. On iPhone, tapping outside an input dismisses the keyboard and transaction sheets close through their explicit actions. Suggestions occupy a separate strip above the keyboard and inside the layout. Search-only pages may dismiss the keyboard on scroll.
- The transaction form ends with one card (Split this transaction, Items, Leave out of spending) and two buttons side by side: Delete in red on a card, Save as Template in the brand's colour on its own tint.
- A link in a title row adds no space: every heading stands equally far from its card. Upcoming uses the rows of the Loans & BNPL card, without a button: a payment is recorded from the row's page or by holding the row.
- The transaction and loan forms show their amount big in the middle under its name, without a card. Its digits slide into place as they are typed, and at once with Reduce Motion. Clear sits beside the last visible digit.
- The Subscription and Bill forms are three cards without lines between their rows: the logo beside the name with amount, category, and (while shown in Bills) the account and Paid with, then Billing, then Payment with one short sentence. An account is a chip with its bank's logo (24 pt) and name. Save changes and the centered Delete Subscription action scroll below them.
- A chosen picture opens a crop page: a square that is always filled, the rest of the picture dimmed around it, and below it a preview in its final shape (a rounded tile for logos, a circle for the profile). Pinch, drag or double tap; Cancel and Done are at the top.
- Home has one Bills & Debt card: what is left to pay this month, then the debt and what is overdue or due next (in the warning colour when overdue). It opens one page with a Bills / Debt switch that scrolls away with the page. The title and its buttons stand on a solid canvas, as in forms. Bills: the month with the amount left in large bold digits, a thin bar and "RM… paid of RM…"; To pay as one card of rows (tick, logo, name, due date, amount); Paid folded, its rows muted with a check. Another month slides in from the side it lies on and pushes the old list out, while the card with the month stays. Due dates are words: "Due today", "Due in 3 days", "10 days overdue" with a warning icon.
- Home's spending card: "Spent this week" and the W / M / Y switch in one row, the amount in large bold digits, a small label with the change against the period before, and the chart across the whole card with a faint dashed line for each label. It opens on the current Monday–Sunday week. The line and labels glide to the new range, the amount rolls, and the dot at the end has a thin ring in the card's colour.
- The Light-mode trend uses a 3-point orange line without glow and a fill that fades from 14% orange to clear. Dark keeps its 4-point line, glow, and original gradient.
- Another month slides in from the right, an earlier one from the left, and pushes the old list out. The card with the month stays.
- Paybacks: To collect and To pay in one card, a card for each open person with the largest amount first, the Bill Splits row, and Settled folded. Owed to the user is green, owed by the user plain text. A person's page has one balance, Add and Paid back side by side, Ask for payment as a plain button below them while they owe the user, and History as one card of rows. Ask for payment has the amount, the QR as it will be sent, the accounts that have one, and the message, with Copy message and Share QR at the bottom. Questions about bank payments are system alerts on Home, one at a time. New payback and Paid back follow the other forms: selector, big centred amount, people as chips.
- Debt: one card with Total owed, the next 30 days and what is overdue. Upcoming is one card of rows, with the rows of the Loans & BNPL card in Goals and no buttons, its logos 14 from every edge and its corner (27) running round theirs. Active debts are a card each: badge, name, provider, what remains, a thin bar, the monthly amount and "1 of 12 paid". Monthly repayments is a small bar chart that opens Repayments. Completed is folded.
- A plan's page shows what remains, a short list of facts and folded cards (Schedule, Payments, Cost, About), with one peach Record payment button at the bottom. When one folds, the cards below stay right under its edge. A folded card is a title, a count and a chevron; the cards below stay right under its edge while it opens and closes. Provider badges are the provider's own app icon, or a bank icon for another lender. A paid instalment is muted, with a green tick and "Paid" before its date.
- The full schedule is a list of folded cards with the title and what is left to pay. The next month is open. After six cards a centred Show all follows. Month keeps individual unpaid instalments. Provider has one row per plan with its picture, count and subtotal. The next due date sits below the count. Paid groups by plan in both views and shows a compact count such as 5 of 9, with the latest due date in Month or the lender name in Provider. The row opens the plan with Schedule expanded. The lower edges of cards and of the Show all group follow the content as it folds.
- The "Loans & BNPL" add sheet has an Instalment plan / Running balance switch, the amount, provider chips with logos, then Purchase, Tenure, Charges, Schedule, Paid from and Payment. The chosen chip and tile are always scrolled into sight.
- A new instalment plan has one row under the amount, "Fill in from TikTok screenshots". Its result is one line under the row, muted when the form was filled in and in the warning colour for a problem. With more than one plan in the images a dialog lists each name and total. Edit plan has the same row for a TikTok plan, "Update from TikTok screenshots", and its line names what changed.
- An item's picture shows the item alone on white, with room around it. The crop page's White background switch keeps the original instead.
- Loans & BNPL in Goals: a plan's name has one line and ends with a whole word, without "…". Logos there are 46 on both platforms.
- What is filled in while someone types never changes a row's height: the Category row holds two lines, and a suggestion drops into it with "Auto" under the title.
- A plan's header keeps clear of the bar's buttons: a name too long for one line takes two, in the lender's place.
- Deleting or disconnecting asks in a centred alert with Cancel, never in a bubble on the control.
- An Upcoming row has its title, then one line with when it is due and the number of instalments or what was paid, and the amount on the right.
- Work without a known end shows the shared dot loader, beside its words. Form cards filled in by Trekk arrive one after another from the top.
- A payment for several plans keeps the bank's name and shows the provider's logo. On a plan's own page it shows only that plan's share.
- A plan for identical orders is titled "2× Name", with the number first so that a cut name keeps it. Quantity is a stepper row under the name; amounts that are typed are then named "per order", and what is worked out is for all of them.
- A payment for a plan uses the plan's picture in place of the category symbol. The instalments listed in the plan form look like those on the plan's page, with a green tick when paid.
- BNPL plans don't appear in Recent Activity when added. Each paid instalment shows there as an expense in the plan's category, named after the plan.
- Bills & Debt uses the solid secondary canvas with shared cards. An estimate says "Estimate" beside its date. A possible late charge is a card of its own with a Charged button, and is in no total until then.
- Deleting an in-use category opens a dark From/To sheet with category icons, one destination picker and a separate Move & Delete action.

- Standalone active filter rows stay aligned with page margins, keep clear controls fixed, and fade only edges with more chips to scroll. Rounded form selectors keep their own full-width scrolling boundary.

- Labeled account selectors use a rounded, clipped surface with scrollable content padding. In comparable edit forms, Delete is left of Save.

- Category management overview cards show the category icon and name; subcategories remain in the category editor and pickers. Labelled account selectors keep a separate 8-point gap above the rounded scrolling container.

- PayLater account logos follow the provider in the linked account profile, using PayLaterProvider image assets; explicit account icon choices win and unknown providers retain the generic icon. Individual debt pictures stay independent.

- Spending previews three recipient groups and opens a searchable, sortable full ranking. Groups use report merchant keys and net spending, with the complete filtered spending total as the percentage denominator. Identical display names retain separate keys; generic initials do not imply a verified brand.

- Statistics ends with Spending Activity. All periods use numberless week columns and seven weekday rows, with square tile sizing derived from the available width. Short periods sit near the centre of a five-month context. Narrow annual views show two consecutive bands in one card, with blank padding beyond the ends of a calendar year. Dates outside the Statistics range use a subdued neutral fill and flat geometry. Only elapsed dates in the selection can be inspected. Future dates within the selection use a quieter fill. The same cells reveal from right to left on entry and after a Statistics filter is applied. Filter changes show one neutral grid immediately and wait until it is visible to reveal its colours. The grid and labels stay in place during the reveal, and the cells still tilt into 3D. Drag across the overview to inspect days. When zoomed or in 3D, hold briefly before dragging to inspect. Normal dragging pans or orbits the graph. The selected day can open Transactions with the same filters and that day’s dates.

### Reusable interface patterns

- Before adding a control, search both apps for an equivalent component and its consumers. Keep equivalent screens consistent across platforms while preserving platform-specific interaction and accessibility.
- Fixed page-level choices use `SegmentedSelector` with `onPage: true` on iOS and `Segments` on Android, as on Bills & Debt. In-card choices use their existing in-card variants.
- Page search uses `SearchField` on each platform: the leading search icon, clear action, keyboard behaviour and rounded surface stay together.
- A summary-card action sits in the card's header beside its heading, using `MoreLink`; keep its touch area and accent styling.
- Related list rows share a rounded surface and inset hairline separators. Use lazy rows for long lists, keep each row's padding independent of the outer surface and allow text to expand. Individual cards remain appropriate for independent items.
- Follow the surrounding card's spacing and semantic theme colours; do not add a second surface around an existing control. Use the shared icon registry and existing asset aspect ratios: ordinary account and category badges are 40 pt/dp, with smaller sizes only where the context calls for them.

- In grouped cards, dividers run between rows only: start at the text for icon rows, and end at the existing content margin (14 pt/dp for standard `CardRow`, 16 for account and filter rows). Android `Rows` takes `endInset` when its container has no horizontal content padding; keep it zero inside already-inset parents. Do not alter full-width structural separators or row padding.

- In an identified edit form, use Delete and Save changes for paired actions. Keep the destructive action first, and stack the buttons when the labels need more room. Confirmation dialogs retain the item context. Android forms keep IME padding but do not attach IME nested scroll.
