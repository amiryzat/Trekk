# Shortcuts Setup Guide

Set up Apple Shortcuts to automatically log TNG and Ryt Bank notifications in Trekk.

## Prerequisites

1. Trekk installed and running on your iPhone
2. TNG and Ryt Bank accounts created in Trekk (Accounts tab → +)

## Step 1: Create the TNG automation

1. Open **Shortcuts** → **Automation** tab → **+**
2. Choose **App Notification** (or search "notification")
3. Select **Touch 'n Go eWallet** as the app
4. Tap **Next**
5. Tap **New Blank Automation** (or **Add Action**)
6. Search for **"Log Transaction"** (the Trekk intent)
7. Set **Provider** to **Touch 'n Go**
8. For **Notification Text**, tap the field → choose **Shortcut Input** (the notification content variable)
9. Set **Run Immediately** (not "Ask Before Running") so it logs without a prompt
10. Tap **Done**

## Step 2: Create the Ryt Bank automation

Repeat Step 1, but:
- Select **Ryt Bank** as the notification source app
- Set **Provider** to **Ryt Bank**

## Step 3: Test it

1. Make a small payment with TNG or Ryt Bank
2. When the notification arrives, the automation fires
3. Open Trekk → the **Needs Review** section shows the new item
4. Tap it to fill in the amount, type and category, then save

## How it works

- The intent checks for OTP/TAC messages and discards them (never stored)
- Payment notifications create a review item with the provider and timestamp
- No raw notification text is stored in the app
- You confirm and fill in details manually

## Troubleshooting

- **"Log Transaction" not found in Shortcuts?** Make sure Trekk is installed and has been opened at least once.
- **No review item appears?** Check that you created the matching account in Trekk (e.g. a Touch 'n Go account with provider set to TNG).
- **OTP discarded?** That's correct — OTP/TAC messages are filtered out for privacy.

## Notes

- The notification trigger requires iOS 27+
- Automations run on the phone only (not in the simulator)
- Phase 0: collect redacted notification samples to build real parsers later
- When sharing samples, replace names, amounts, account numbers and reference numbers with fake values
