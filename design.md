# Premium iOS Expense Tracker

## Objective

Design an original iPhone dashboard that pairs minimalist digital banking aesthetics with frosted glass, warm orange gradients, and subtle ambient lighting.

- **Reference 1** informs the bank card material, reflective borders, dimensional lighting, smooth gradients, and illuminated edges.
- **Reference 2** informs the dark dashboard, orange accents, financial data visualisation, transaction list, and minimalist components.

Use both references as visual inspiration and create an original layout.

The Android app uses the same colours, cards and layout (`Android/app/src/main/java/com/amiryzat/trekk/ui/Theme.kt`), with Roboto, Material icons and Android's own dialogs, pickers and back gesture.

**Sign-in page and Profile (both apps).** The tab glow, the logo made of white dashes that gather and drift (black in Light), and a large title with nothing under it. Below, as pills: Sign in with Google (text colour, with Google's own logo) and Sign in with email or username (raised), then "Don't have an account? Sign up" as text, with Sign up in orange. Never a third button. Sign up is one thing per page (email, password, username), with a three-part bar, 4 pt high and orange, beside the back arrow; the code page belongs to the first part. Every other step has a title, pill fields with a leading icon, "Forgot password?" on the right under the password, one line under the main button that leads to the other page ("Already have an account? Sign in", "Don't have an account? Sign up", the last words in orange), which stays above the keyboard, and the same button, now orange and dimmed until the fields are filled in. Errors stand above the button and wrap. Pages slide sideways in 0.42 s while the button stays and moves with the keyboard; a mistake keeps the keyboard open. No paragraphs, hints or reassurances on these pages: a placeholder is only the name of the field, and only a mistake gets a sentence. Password fields end with an eye in a 44 pt touch area. After Sign Out the same page returns as "Welcome back". Profile is the first card in More: the picture, or the first letter of the username, or a person icon. Account & Security uses the grouped cards of More, with Verify in apricot at the end of an email that isn't verified (its page looks like the code page of signing up), with Sign Out and Delete Account in red at the bottom. Home's avatar shows the same picture.

## 1. Visual Identity and Colour Palette

| Role | Value |
| --- | --- |
| Background | `#080808` |
| Secondary background | `#111111` |
| Card surface | `#191919` |
| Elevated surface | `#242424` |
| Primary accent | `#FF7938` |
| Secondary accent | `#FFAA70` |
| Burnt orange | `#E95D20` |
| Primary text | `#FFFFFF` |
| Secondary text | `#A1A1A1` |
| Subtle borders | `rgba(255,255,255,0.10)` |

Use warm orange and amber gradients selectively, progressing from deep charcoal through dark burnt orange and warm orange to soft light orange. Reserve bright orange for important financial information and interactive elements.

## 2. Overall Design Language

Use deep black backgrounds, soft ambient orange illumination, frosted-glass materials, subtle translucent overlays, thin reflective borders, and smooth gradients. Create realistic depth with soft shadows and large rounded corners. Use minimalist iconography, generous spacing, and a clear visual hierarchy to give the app a refined fintech aesthetic.

## 3. Bank Cards

Give the cards a dark translucent upper section, a subtle charcoal-to-burnt-orange gradient, and a diffused glow concentrated along the bottom and edges. Use a thin semi-transparent white border, soft reflective highlights, and a corner radius of about 20–24 pt. Apply subtle background blur and layered transparency where they add depth. The result should evoke the dimensional lighting of a premium physical bank card.

Each card includes the issuer logo, chip illustration, cardholder name, masked number, expiry date, and Visa or Mastercard-style network branding. Let users swipe horizontally between saved cards.

## 4. Dashboard Layout

### Header

Show a greeting such as “Good morning” with the user’s name under it, a notification icon, and the user’s profile avatar on the right. Keep the layout minimal, with comfortable spacing.

### Total Balance

Place a large balance amount under the “Total Balance” label and provide a small visibility toggle. Show the percentage change from the previous month and add a subtle orange glow behind the balance area.

### My Cards

Pair the “My Cards” heading with a “See All” action. Show the selected card prominently in a horizontal carousel, using the layered gradients and lighting described above.

### Income and Expenses Overview

Display “Total Income” and “Total Expenses” as distinct values with small orange and neutral indicators. Show the trend as a smooth orange line with a soft glow, a subtle orange gradient fill underneath, and minimal grid lines. Provide a Week, Month, and Year period selector.

### Recent Transactions

Stack transactions vertically in subtle dark-grey containers. Each row includes a circular orange-tinted category icon, transaction name, category or merchant, date, and right-aligned amount. Make incoming and outgoing amounts easy to distinguish while keeping the rows visually quiet.

Example transactions include Salary, Groceries, Food & Dining, Transportation, Shopping, and Subscription.

### Bottom Navigation

Use a native-feeling iOS tab bar with five destinations in this order:

1. Home
2. Statistics
3. Cards
4. Transactions
5. Profile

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

- Dark uses a black canvas with one orange glow in the top-right corner of Home, Transactions, Goals, and More. Light uses an off-white canvas with flat white cards, hairline borders, and charcoal text. Both use orange accents.
- Light pairs warm coral orange controls and chart marks with peach badges and a stronger orange for readable links.
- Shared cards use solid theme surfaces and subtle borders. The native tab bar and navigation controls follow the selected appearance.
- Account cards are near-black with a soft glow in the bottom right corner, in the colour of the bank's logo or of the chosen design, and a thin edge in the same colour. They show the logo, name, kind, balance, and this month's income and spending, and look the same in Dark and Light.
- My Cards is a stack with right-peeking layers. The cards follow horizontal drags and spring into place on release. Only cards that come next peek out, so nothing sits behind the last one. Small bare dots sit close beneath the deck: the active one is a short bar in the text colour, and a plus stands for Manage cards. Choosing a dot further away flips through the cards in between.
- The account cards come first, in the user's order. The total is only on the last page, Manage cards.
- The accounts screen is a wallet: cards fan out from one pile, a tapped card springs to the top while the others slide into a pile below, and a held card can be moved. In the editor the glow fades over, the logo pops and one light crosses the card.
- In the accounts list the balance is the strongest figure of a row; this month's income and spending sit small under it.
- After payments were logged, a slim glass bar slides in above the tab bar ("Logged 2 new transactions", Review in orange). It follows a finger down and leaves after 8 seconds.
- On the trend chart a line, a dot and a short text glide with the finger along the curve, in one piece.
- The logo is one flat shape, black on white in Light and white on black in Dark. Clear, Tinted and Android themed icons recolour the same shape.
- Buttons, cards and rows shrink to 97% and dim while pressed, then spring back. With Reduce Motion they only dim.
- The account cards can be caught while they move, and a swipe goes where the finger was heading. Going back, the previous card slides in over the stack on both apps. Pages on Android settle on springs without bouncing.
- Pages added in build 76 (Reports, Net Worth, Money Plan, Trips, Who Owes Who and others) use the same solid canvas, shared cards and rows as the other secondary pages.
- Typography is the system font (SF Pro), not a bundled typeface.
- The tab bar is icon-only: Home, Transactions, Add (+), Goals, More.
- Home "Recent Activity" is one card with a `View >` link. It opens the Transactions tab with a full-width slide in from the right while Home shifts left slightly and dims underneath. The Transactions tab shows one card per day with faint inset dividers. Both lists share compact row sizing. Home includes the date in each row subtitle. Income is green.
- A row's title shows only the note and merchant the user kept. The category is the title only when both are empty.
- While the merchant or note is being typed, earlier ones appear as chips.
- Transaction rows are always two lines. Transfers are titled with the accounts (`Touch N Go → Aeon Bank`), not a person's name. The amount sits in its own column, at least 80 pt wide, so rows line up.
- Secondary screens, sheets, and add/edit forms use solid theme backgrounds.
- Spending by Category shows the selected period beneath its heading. It defaults to the current month and follows the filters while any is on, with one more line for the number of payments, income and transfers. With only income chosen it is Income by Category; with only transfers just that line stays, on its own card. Opening the filter slides this card down in one piece and uncovers the dates behind it.
- Choices in a filter are chips that wrap (`ToggleChip`, Kotlin `ToggleChips`): filled orange with dark text when chosen. Filters that are on are orange text on a card-coloured capsule with an ×, in one row that scrolls sideways under the search field, with a round × for all of them at the end.
- The More page groups related settings into shared cards with a small grey title above each. Rows show the icon badge, title and subtitle, and the lines between them start at the text.
- Content that scrolls under the status bar blurs and fades. There is no hard edge, and the clock stays readable in Dark and Light.
- The Appearance card in More shows the active mode and has no trailing chevron. The choice persists on the device, with Dark as the default.
- Goals starts with a title-case Subscriptions section. Its card shows the monthly MYR total beside the shared Add pill, and each row opens its settings.
- In Edit Subscription, Save changes and the centered Delete Subscription action scroll below Category with the rest of the form.
- Home has one Bills & Debt card: what is left this month, then the debt and its next bill (in the warning colour when overdue). It opens one page with a Bills / Debt switch at the top. Bills has a month selector, payment summary, coverage by account, and a checklist with a checkmark and strikethrough for paid bills. Unpaid due dates use English ordinals, such as `Due 5th`.
- Home Spending Trend opens on the current Monday–Sunday week. Month and year are still available in the range picker. On both apps the line, gridlines and labels glide to the new range.
- The Light-mode trend uses a 3-point orange line without glow and a fill that fades from 14% orange to clear. Dark keeps its 4-point line, glow, and original gradient.
- Bills & Debt → Debt → Loans & BNPL follows the competitor's BNPL structure in Trekk's theme: a card grouped by provider with neutral initial badges (no brand logos), a "Loans & BNPL" add sheet with an Instalment plan / Running balance switch, tenure tiles, Compare rates, charcoal hero cards on the provider and plan screens, and solid bottom action bars.
- BNPL plans don't appear in Recent Activity when added. Each paid instalment shows there as an expense in the plan's category, named after the plan.
- Bills & Debt (Home and More) uses the solid secondary canvas with shared cards. Estimates carry a dashed apricot "Estimate" tag, possible late charges a dashed warning "Possible fee" tag, and confirmed figures a solid green "Confirmed" tag.
- Deleting an in-use category opens a dark From/To sheet with category icons, one destination picker and a separate Move & Delete action.
