# Shortcuts setup

This file is for iPhone. On Android, open Trekk → More → Smart Automation; no Shortcuts are needed.

Trekk logs bank and e-wallet notifications through an Apple Shortcuts automation. The in-app guide (More tab) installs a pre-configured, signed shortcut; this file is the short version.

## Prerequisites

1. Trekk installed on your iPhone and opened once.
2. An account in Trekk for each app you use, with the matching provider (Ryt, GXBank, Touch 'n Go). Accounts tab → +.
3. Notifications for those apps turned on in iOS Settings.

## Notification automation

1. More tab → Notification setup → install the shortcut (**Add Automation**).
2. In Shortcuts → Automation, open it and pick the apps in the notification trigger: **Ryt Bank, GXBank, Touch 'n Go eWallet** (and any other bank app you use). Only apps on this iPhone matter; bank apps on an Android phone are linked in Trekk there. Add **Wallet** and **Setel** too, if you use them:
   - **Wallet** tells Trekk when an Apple Pay payment was declined, so it isn't counted.
   - **Setel** tells Trekk the final fuel price, so it replaces the amount your bank had on hold.
3. Set it to **Run Immediately**, not "Ask Before Running".

Include every app you move money between. A transfer between two of your accounts is only paired into one Transfer when both apps' notifications reach Trekk. If one app is missing, that side shows up as a separate expense or income.

## Apple Pay

More tab → Apple Pay setup installs the Wallet-trigger shortcut that logs card payments.

## What gets logged

- OTP/TAC messages are discarded before any parsing.
- Recognised notifications (Ryt sent/paid/card/received, GXBank received and outgoing transfer, Touch 'n Go received and outgoing transfer, Maybank received, Scan & Pay and FPX payments, AEON Bank received and payments) become confirmed transactions, and a local notification confirms each log.
- Without internet the bank's notification doesn't reach the iPhone. Once it is back online, Apple usually delivers only the newest one for each app; Trekk files it at the time written in it. Add the others with More → Statement Import, from a screenshot of the bank's history.
- An alert in a wording Trekk doesn't know is recorded when it plainly says that the payment went through and has one amount and one name. Others go to the Review Inbox with their raw text so you can convert or dismiss them. After each update Trekk reads them again.
- A declined Apple Pay payment is removed when Wallet's "Declined" notification arrives.
- Setel's final price replaces the amount on hold. If the bank's alert hasn't come yet, it waits in the Review Inbox.
- Apple Wallet bare-amount notifications are skipped, because the bank's own notification has the details.
- Each logged expense gets a category from what you chose for that shop before, then a built-in list of common chains. Common chains are saved under their usual name (7-ELEVEN MALAYSIA SDN BHD becomes 7E), and other shops lose the SDN BHD part. Names of people stay in Other. Shops the list doesn't know are categorised afterwards by the on-device model (Apple Intelligence), right after the log or when you next open Trekk. These show **Auto**; change one and Trekk uses your choice for that shop from then on.

## Troubleshooting

- **Nothing is logged:** open Shortcuts → Automation and check the automation still exists, lists your apps, and is set to Run Immediately. After reinstalling the app from Xcode, an automation can stop firing; re-pick Trekk's action in it.
- **"Log Bank Alert" not found:** open Trekk once, then reopen Shortcuts.
- **A transfer shows as expense + income:** one app's notification did not reach Trekk. Check that app is in the automation.
- Do not share real notification text. When sending samples for a new parser, replace names, amounts and reference numbers with fake values.

## Subscription payments

If Trekk has already logged the charge, **When I tick it** offers eligible expenses to link before recording a new one. **Automatically** records an expense when Trekk is active on or after the due date, unless a nearby expense matches the amount, payer and merchant. A bank alert that arrives after Trekk records an expense can still cause a second entry. Use **Reminder only** if the bank logs a payment that may arrive late. To reopen a cycle, tap its checkmark in Bills. This keeps expenses you linked from Transactions.

After changing a subscription's payment mode, scroll below **Category** and tap **Save changes**.

## PayLater and loan instalments

Adding a plan in **Bills & Debt → Debt** doesn't log anything; each instalment counts as spending when it's paid. If your bank's notification already logs the instalment payment (for example a Ryt transfer to Shopee or TikTok), set the plan's **How is it paid?** to **Reminder only** and tick it in **Bills**. Otherwise **When I tick it** and the bank alert would each log the same payment.
